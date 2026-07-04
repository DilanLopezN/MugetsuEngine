-- Cliente Mugetsu.
-- screen = "menu" (login/registro/criação) | "play" (jogo/editor).
-- Movimento autoritativo no servidor + predição local; INSERT abre editores
-- (desabilitado na build de jogo — ver src/build.lua e tools/build).

-- boot: monta game-assets externo + lê server.cfg/env, e aplica opções salvas
-- (requires inline: main.lua está no teto de 200 locals do LuaJIT)
require("src.config").init()
require("src.options").load()

local Net = require("src.net")
local Buffer = require("src.buffer")
local P = require("src.packets")
local Gfx = require("src.gfx")
local Tileset = require("src.tileset")
local MapData = require("src.mapdata")
local Render = require("src.render")
local Camera = require("src.camera")
local Player = require("src.player")
local Sprite = require("src.sprite")
local Editor = require("src.editor")
local AdminMenu = require("src.adminmenu")
local MapProps = require("src.mapprops")
local Menu = require("src.menu")
local Floaters = require("src.floaters")
local NpcEditor = require("src.npceditor")
local ItemEditor = require("src.itemeditor")
local ItemGfx = require("src.itemgfx")
local Inventory = require("src.inventory")
local Equipment = require("src.equipment")
local SpellEditor = require("src.spelleditor")
local Hotbar = require("src.hotbar")
local AnimEditor = require("src.animeditor")
local SpriteEditor = require("src.spriteeditor")
local Anim = require("src.anim")
local Audio = require("src.audio")
local ItemDB = require("src.itemdb")
local Shop = require("src.shop")
local ShopEditor = require("src.shopeditor")
local Chat = require("src.chat")
local Party = require("src.party")
local Trade = require("src.trade")
local Bank = require("src.bank")
local Nip = require("src.nip")
local Quest = require("src.quest")
local QuestEditor = require("src.questeditor")
local ClassEditor = require("src.classeditor")
-- ClanEditor é carregado via require inline (o chunk principal está no teto de
-- 200 locals do LuaJIT; adicionar um local aqui estoura o limite).
local Special = require("src.special")
local ResourceEditor = require("src.resourceeditor")
local CraftEditor = require("src.crafteditor")
local Craft = require("src.craft")
local Friends = require("src.friends")
local Picker = require("src.picker")
local NpcDB = require("src.npcdb")
local SpellDB = require("src.spelldb")

local screen = "menu"  -- "menu" | "play"
local mode = "game"    -- (em play) "game" | "menu" | "editor"
local map, mapNum = nil, 1
local camera, player, editor, adminmenu, mapprops, menu, npcEditor, itemEditor, inventory, equipment, font
local spellEditor, hotbar, animEditor, spriteEditor, shopEditor, shop, bank, chat, party, trade, tops
local questLog, questOffer, questEditor, special
local resourceEditor, craftEditor, craft, friends, classEditor, dojutsuEditor
-- clanEditor mora em require("src.clandb").editor (evita mais um local no chunk)
local lastWhisper = nil  -- último jogador que me sussurrou (p/ /r responder)
local resourceDefs = {} -- [num] = def (stamps dos recursos, p/ render/colisão)
local mapResources = {} -- [slot] = { defNum, x, y, exhausted } (recursos do mapa atual)
local resBlocked = {}   -- ["x,y"]=true: células bloqueadas por recursos (predição)
local RES_GRID = ResourceEditor.GRID
-- alvo explícito (clique): >0 = player (grupo/troca/duelo + spells tipo Alvo),
-- <0 = NPC no slot -idx (só spells tipo Alvo). Sincronizado com o servidor via C_TARGET.
local targetIdx, targetName = 0, ""
local drag = nil -- arraste de item/spell: { src="inv"|"eq"|"spell", slot=i, num, icon, name }
local spellFx = {} -- efeitos visuais de spell: { x, y, t, typ, anim, dur }
local domains = {} -- domínios ativos por caster idx: { anim, place, offX, offY, scale, t, dur }
local bubbles = {} -- balões de fala por idx: { text, t, dur }
local projectiles = {} -- projéteis em voo por id: { x, y, dir, range, speed, anim, t, maxT }
local stunUntil = 0 -- love.timer.getTime() até quando estou atordoado (sem andar/agir)
PersistAnims = PersistAnims or {} -- visuais persistentes de técnicas por "owner:spell" (usa campos da aba Domínio)
CastBar = nil -- barra de cast do próprio player { name, t, dur } (GLOBAL: limites de locals/upvalues)
local connState = "offline"
local status = ""
local toast, toastT = "", 0
local myIndex = 0
local remotePlayers = {}
local npcs = {} -- [slot] = Player
local groundItems = {} -- [slot] = { num, value, x, y }
local vit = { hp = 100, maxHp = 100, mp = 50, maxMp = 50, ear = 0, maxEar = 0, level = 1, exp = 0, nextExp = 100 }
local startMode = nil -- debug: "editor" | "npc" | "item" (via env)

----------------------------------------------------------------------
local function send(id, fill)
    local b = Buffer.new(); b:writeInt32(id); if fill then fill(b) end; Net.send(b)
end
local function sendGuest(name, sprite) send(P.C_HELLO, function(b) b:writeInt32(P.PROTOCOL_VERSION); b:writeString(name); b:writeInt32(sprite) end) end
local function sendLogin(l, p) send(P.C_LOGIN, function(b) b:writeInt32(P.PROTOCOL_VERSION); b:writeString(l); b:writeString(p) end) end
local function sendRegister(l, p, s) send(P.C_NEW_ACCOUNT, function(b) b:writeInt32(P.PROTOCOL_VERSION); b:writeString(l); b:writeString(p); b:writeString(s) end) end
local function sendAddChar(name, sex, class, sprite, vila, look)
    send(P.C_ADD_CHAR, function(b)
        b:writeString(name); b:writeByte(sex); b:writeInt32(class); b:writeInt32(sprite); b:writeByte(vila)
        -- aparência em camadas (criação nova); sem base = modo sprite numérico
        if look and look.base and look.base ~= "" then
            b:writeByte(1); b:writeString(look.base); b:writeInt32(look.tone or 0)
            b:writeString(look.hair or ""); b:writeString(look.eyes or ""); b:writeString(look.clothes or "")
        else
            b:writeByte(0)
        end
    end)
end
local function sendMove(dir) send(P.C_MOVE, function(b) b:writeByte(dir) end) end
local function sendDir(dir) send(P.C_DIR, function(b) b:writeByte(dir) end) end
local function sendAttack() send(P.C_ATTACK); if player then player:startAttack() end end
local function warpMap(num)
    num = math.max(1, math.min(300, num)); if num == mapNum then return end
    send(P.C_WARP_MAP, function(b) b:writeInt32(num) end)
end
local function saveMap(num, m) send(P.C_SAVE_MAP, function(b) MapData.write(b, num, m) end) end
local function sendSaveNpc(def) send(P.C_SAVE_NPC, function(b) NpcEditor.writeDef(b, def) end) end
local function sendSaveItem(def) send(P.C_SAVE_ITEM, function(b) ItemEditor.writeDef(b, def) end) end
local function sendUseItem(slot) send(P.C_USE_ITEM, function(b) b:writeInt32(slot) end) end
local function sendDropItem(slot) send(P.C_DROP_ITEM, function(b) b:writeInt32(slot); b:writeInt32(0) end) end
local function setToast(t) toast = t; toastT = 2.5 end

----------------------------------------------------------------------
local function sendUseStatPoint(statNum) send(P.C_USE_STAT_POINT, function(b) b:writeByte(statNum) end) end
local function sendUnequip(eqSlot) send(P.C_UNEQUIP, function(b) b:writeByte(eqSlot) end) end
local function sendEquip(slot) send(P.C_EQUIP, function(b) b:writeInt32(slot) end) end
local function sendMoveInv(from, to) send(P.C_MOVE_INV, function(b) b:writeInt32(from); b:writeInt32(to) end) end
local function sendSaveSpell(def) send(P.C_SAVE_SPELL, function(b) SpellEditor.writeDef(b, def) end) end
local function sendCastSpell(slot) send(P.C_CAST_SPELL, function(b) b:writeInt32(slot) end) end
local function sendHotbarUse(slot) send(P.C_HOTBAR_USE, function(b) b:writeInt32(slot) end) end
local function sendHotbarChange(slot, typ, num) send(P.C_HOTBAR_CHANGE, function(b) b:writeInt32(slot); b:writeByte(typ); b:writeInt32(num) end) end
local function sendSaveAnim(def) send(P.C_SAVE_ANIM, function(b) AnimEditor.writeDef(b, def) end) end
local function sendSaveShop(def) send(P.C_SAVE_SHOP, function(b) ShopEditor.writeDef(b, def) end) end
local function sendSaveSprite(def) send(P.C_SAVE_SPRITE, function(b) SpriteEditor.writeDef(b, def) end) end
local function sendSetSprite(num) send(P.C_SET_SPRITE, function(b) b:writeInt32(num) end) end
local function sendAdmin(action, target, value, text)
    send(P.C_ADMIN, function(b)
        b:writeByte(action); b:writeInt32(target or 0); b:writeInt32(value or 0); b:writeString(text or "")
    end)
end
local function sendReqTops(kind) send(P.C_REQUEST_TOPS, function(b) b:writeByte(kind or 0) end) end
local function sendTogglePK() send(P.C_TOGGLE_PK) end
local function sendQuestAccept(num) send(P.C_QUEST_ACCEPT, function(b) b:writeInt32(num) end) end
local function sendSaveQuest(def) send(P.C_SAVE_QUEST, function(b) Quest.writeDef(b, def) end) end
local function sendSaveClass(def) send(P.C_SAVE_CLASS, function(b) ClassEditor.writeDef(b, def) end) end
local function sendTransform(num) send(P.C_TRANSFORM, function(b) b:writeInt32(num) end) end
local function sendSummon(num) send(P.C_SUMMON, function(b) b:writeInt32(num) end) end
local function sendDojutsu(num) send(P.C_DOJUTSU, function(b) b:writeInt32(num) end) end
local function sendSaveResource(def) send(P.C_SAVE_RESOURCE, function(b) ResourceEditor.writeDef(b, def) end) end
local function sendSaveCraft(def) send(P.C_SAVE_CRAFT, function(b) CraftEditor.writeDef(b, def) end) end
local function sendReqCrafts() send(P.C_REQUEST_CRAFTS) end
local function sendCraft(num) send(P.C_CRAFT, function(b) b:writeInt32(num) end) end
local function sendInteract() send(P.C_INTERACT) end
local function sendBuy(slot) send(P.C_BUY_ITEM, function(b) b:writeInt32(slot) end) end
local function sendSell(slot) send(P.C_SELL_ITEM, function(b) b:writeInt32(slot) end) end
local function sendCloseShop() send(P.C_CLOSE_SHOP) end
local function sendDeposit(slot, amount) send(P.C_DEPOSIT_ITEM, function(b) b:writeInt32(slot); b:writeInt32(amount or 0) end) end
local function sendWithdraw(slot, amount) send(P.C_WITHDRAW_ITEM, function(b) b:writeInt32(slot); b:writeInt32(amount or 0) end) end
local function sendChangeBankSlots(old, new) send(P.C_CHANGE_BANK_SLOTS, function(b) b:writeInt32(old); b:writeInt32(new) end) end
local function sendCloseBank() send(P.C_CLOSE_BANK) end
local function sendChat(channel, msg) send(P.C_CHAT, function(b) b:writeByte(channel); b:writeString(msg) end) end
local function sendFriend(action, name) send(P.C_FRIEND, function(b) b:writeByte(action); b:writeString(name or "") end) end
local function sendPrivate(target, msg) send(P.C_PRIVATE_MSG, function(b) b:writeString(target); b:writeString(msg) end) end
local function sendIgnore(action, name) send(P.C_IGNORE, function(b) b:writeByte(action); b:writeString(name or "") end) end
local function sendOrg(action, name) send(P.C_ORG, function(b) b:writeByte(action); b:writeString(name or "") end) end
local function sendDuel(action, idx) send(P.C_DUEL, function(b) b:writeByte(action); b:writeInt32(idx or 0) end) end
local function sendPartyInvite(idx) send(P.C_PARTY_INVITE, function(b) b:writeInt32(idx) end) end
local function sendPartyAccept() send(P.C_PARTY_ACCEPT) end
local function sendPartyDecline() send(P.C_PARTY_DECLINE) end
local function sendPartyLeave() send(P.C_PARTY_LEAVE) end
local function sendTradeRequest(idx) send(P.C_TRADE_REQUEST, function(b) b:writeInt32(idx) end) end
-- SendTarget/TargetClearIf são GLOBAIS de propósito: o chunk do main.lua está
-- no limite de 200 locals e o handler de pacotes no de 60 upvalues do LuaJIT —
-- globais não contam p/ nenhum dos dois (mesmo padrão de PersistAnims).
function SendTarget(idx) send(P.C_TARGET, function(b) b:writeInt32(idx or 0) end) end
-- solta o alvo explícito se for `idx` (player que saiu / NPC morto)
function TargetClearIf(idx)
    if targetIdx == idx and idx ~= 0 then
        targetIdx, targetName = 0, ""
        SendTarget(0)
    end
end
local function sendTradeAccept() send(P.C_TRADE_ACCEPT) end
local function sendTradeAdd(slot, amt) send(P.C_TRADE_ADD, function(b) b:writeInt32(slot); b:writeInt32(amt) end) end
local function sendTradeRemove(slot) send(P.C_TRADE_REMOVE, function(b) b:writeInt32(slot) end) end
local function sendTradeConfirm() send(P.C_TRADE_CONFIRM) end
local function sendTradeCancel() send(P.C_TRADE_CANCEL) end
local function applyMap(num, m)
    -- só limpa entidades ao TROCAR de mapa; em reload do mesmo mapa (ex.: após
    -- salvar no editor) mantém players/NPCs (o servidor reenvia o que mudou).
    if num ~= mapNum then
        remotePlayers = {}
        npcs = {}
        targetIdx, targetName = 0, "" -- alvo do mapa antigo não vale no novo
        groundItems = {}
        projectiles = {} -- projéteis do mapa antigo não viajam para o novo
        PersistAnims = {} -- visuais persistentes são reenviados pelo servidor quando aplicável
        mapResources = {} -- recursos são reenviados pelo servidor no novo mapa
        resBlocked = {}   -- overlay de colisão de recurso é reenviado no novo mapa
    end
    map, mapNum = m, num
    editor.map, editor.mapNum, editor.camera = m, num, camera
    player.x = math.max(0, math.min(player.x, m.maxX))
    player.y = math.max(0, math.min(player.y, m.maxY))
    local w, h = love.graphics.getDimensions()
    camera:centerOn(player:pixelX(), player:pixelY(), m, w, h)
    status = ("Mapa %d (%dx%d) — %s | Clima: %s"):format(num, m.maxX+1, m.maxY+1, m.name, require("src.weather").name(m.weather))
    editor.status = status
    Audio.playMusic(m.music or "") -- música do mapa (loop; "" para o silêncio)
end

-- posição (em tiles) do conjurador, p/ tocar a Cast Anim nele.
-- idx negativo = NPC (slot = -idx); senão é player (próprio ou remoto).
local function casterPos(idx)
    if idx < 0 then
        local e = npcs[-idx]
        if e then return e.x, e.y end
        return nil
    end
    if idx == myIndex then return player.x, player.y end
    local rp = remotePlayers[idx]
    if rp then return rp.x, rp.y end
    return nil
end
-- entidade conjuradora (p/ a anim seguir o dono): idx<0 = NPC, senão player.
local function casterEntity(idx)
    if idx < 0 then return npcs[-idx] end
    if idx == myIndex then return player end
    return remotePlayers[idx]
end
local function addFx(x, y, typ, anim)
    anim = anim or 0
    local dur = anim > 0 and Anim.duration(anim) or 0
    spellFx[#spellFx + 1] = { x = x, y = y, t = 0, typ = typ, anim = anim, dur = dur > 0 and dur or 0.5 }
    if anim > 0 then -- toca o som da animação (item/npc/spell/recurso)
        local d = Anim.defs and Anim.defs[anim]
        if d and d.sound then Audio.playSound(d.sound) end
    end
end
-- FX preso a uma entidade (segue ela enquanto se move). idx: player=+index, npc=-slot.
local function addFxOn(idx, anim)
    anim = anim or 0
    if anim <= 0 then return end
    local e = casterEntity(idx)
    local tx, ty = 0, 0
    if e then tx, ty = e.x, e.y end -- fallback em tiles se a entidade sumir
    local dur = Anim.duration(anim)
    spellFx[#spellFx + 1] = { attach = idx, x = tx, y = ty, t = 0, typ = 0, anim = anim, dur = dur > 0 and dur or 0.5 }
end

-- recalcula o overlay de colisão dos recursos (mesma lógica do servidor) p/ a
-- predição de movimento no cliente.
local function rebuildResBlocked()
    resBlocked = {}
    for _, r in pairs(mapResources) do
        local d = resourceDefs[r.defNum]
        if d then
            local st = r.exhausted and d.dead or d.alive
            if st then
                for cy = 0, RES_GRID - 1 do
                    for cx = 0, RES_GRID - 1 do
                        local c = st[cy * RES_GRID + cx + 1]
                        if c and c.block ~= 0 then
                            local mx = r.x - (d.originX or 0) + cx
                            local my = r.y - (d.originY or 0) + cy
                            resBlocked[mx .. "," .. my] = true
                        end
                    end
                end
            end
        end
    end
end

-- pacotes de recurso/craft num handler à parte (mantém onMessage abaixo do
-- limite de 60 upvalues do Lua 5.1). Retorna true se tratou o pacote.
local function handleResourceCraft(id, b)
    if id == P.S_RESOURCE_DEFS then
        local n = b:readInt32(); local list = {}
        for _ = 1, n do local d = ResourceEditor.readDef(b); list[d.num] = d end
        resourceDefs = list
        require("src.resourcedb").setAll(list) -- catálogo global p/ o seletor do editor de mapa
        resourceEditor:setDefs(list)
        rebuildResBlocked()
    elseif id == P.S_MAP_RESOURCES then
        mapResources = {}
        local n = b:readInt32()
        for _ = 1, n do
            local slot = b:readInt32()
            local defNum = b:readInt32()
            local x, y = b:readInt32(), b:readInt32()
            local ex = b:readByte()
            mapResources[slot] = { defNum = defNum, x = x, y = y, exhausted = (ex ~= 0) }
        end
        rebuildResBlocked()
    elseif id == P.S_RESOURCE_STATE then
        local slot = b:readInt32(); local ex = b:readByte()
        if mapResources[slot] then mapResources[slot].exhausted = (ex ~= 0) end
        rebuildResBlocked()
    elseif id == P.S_CRAFT_DEFS then
        local n = b:readInt32(); local list = {}
        for _ = 1, n do local d = CraftEditor.readDef(b); list[d.num] = d end
        craftEditor:setDefs(list)
        craft:setDefs(list)
    elseif id == P.S_NPC_DEFS then
        local n = b:readInt32(); local list = {}
        for _ = 1, n do local d = NpcEditor.readDef(b); list[d.num] = d end
        NpcDB.setAll(list)      -- catálogo global (p/ pickers por nome)
        npcEditor:setDefs(list)
    elseif id == P.S_SPELL_DEFS then
        local n = b:readInt32(); local list = {}
        for _ = 1, n do local d = SpellEditor.readDef(b); list[d.num] = d end
        SpellDB.setAll(list)    -- catálogo global (p/ pickers por nome)
        spellEditor:setDefs(list)
    else
        return false
    end
    return true
end

local function onMessage(id, b)
    if handleResourceCraft(id, b) then return end
    if id == P.S_HELLO_OK then
        myIndex = b:readInt32(); screen = "play"; mode = "game"
        status = "No jogo (slot " .. myIndex .. ")"
        if startMode == "editor" then mode = "editor"; editor:buildUI()
        elseif startMode == "npc" then mode = "npc"; send(P.C_REQUEST_NPCS)
        elseif startMode == "item" then mode = "item"; send(P.C_REQUEST_ITEMS)
        elseif startMode == "spell" then mode = "spell"; send(P.C_REQUEST_SPELLS)
        elseif startMode == "anim" then mode = "anim"; send(P.C_REQUEST_ANIMS)
        elseif startMode == "shop" then mode = "shop"; send(P.C_REQUEST_SHOPS)
        elseif startMode == "sprite" then mode = "sprite"; send(P.C_REQUEST_SPRITES) end
        -- popula os catálogos globais usados pelos seletores por nome dos editores.
        send(P.C_REQUEST_ITEMS); send(P.C_REQUEST_NPCS); send(P.C_REQUEST_SPELLS)
        send(P.C_REQUEST_SHOPS); send(P.C_REQUEST_RESOURCES)
    elseif id == P.S_LOGIN_OK then
        menu:setMessage("Login aceito...")
    elseif id == P.S_NEW_CHAR then
        local n = b:readInt32(); local list = {}
        for i = 1, n do list[i] = ClassEditor.readDef(b) end -- classes válidas p/ criação
        menu:setClasses(list)
    elseif id == P.S_CLASS_DEFS then
        local n = b:readInt32(); local defs = {}
        for _ = 1, n do local d = ClassEditor.readDef(b); defs[d.num] = d end
        classEditor:setDefs(defs)
    elseif id == P.S_CLAN_DEFS then
        -- require locais (não upvalues): o handler de pacotes já está no teto de
        -- 60 upvalues do LuaJIT, então evitamos capturar ClanEditor/clanEditor.
        local CE = require("src.claneditor")
        local n = b:readInt32(); local defs = {}
        for _ = 1, n do local d = CE.readDef(b); defs[d.num] = d end
        local cd = require("src.clandb")
        cd.setAll(defs) -- catálogo global (ficha/ranking/criação)
        if cd.editor then cd.editor:setDefs(defs) end
    elseif id == P.S_MAP_DATA then
        local num, m = MapData.read(b); applyMap(num, m)
    elseif id == P.S_PLAYER_XY then
        local x, y, dir = b:readInt32(), b:readInt32(), b:readByte()
        player:setXY(x, y, dir)
        if map then
            local w, h = love.graphics.getDimensions()
            camera:centerOn(player:pixelX(), player:pixelY(), map, w, h)
        end
    elseif id == P.S_PLAYER_DATA then
        local idx = b:readInt32()
        local name = b:readString()
        local sprite = b:readInt32()
        b:readInt32() -- map
        local x, y, dir = b:readInt32(), b:readInt32(), b:readByte()
        -- aparência em camadas no fim do wire (0 = personagem só de sprite)
        local look = nil
        if b:readByte() ~= 0 then
            look = { sprite = b:readInt32(), base = b:readString(), tone = b:readInt32(),
                hair = b:readString(), eyes = b:readString(), clothes = b:readString() }
        end
        if idx == myIndex then
            player.name, player.sprite = name, sprite -- aprende o próprio nome/sprite
            player.look = look
        else
            local rp = remotePlayers[idx]
            if not rp then rp = Player.new(sprite, name); remotePlayers[idx] = rp end
            rp.sprite, rp.name, rp.look = sprite, name, look
            rp:setXY(x, y, dir)
        end
    elseif id == P.S_PLAYER_MOVE then
        local idx = b:readInt32()
        local x, y, dir = b:readInt32(), b:readInt32(), b:readByte()
        local rp = remotePlayers[idx]; if rp then rp:serverMove(x, y, dir) end
    elseif id == P.S_PLAYER_DIR then
        local idx, dir = b:readInt32(), b:readByte()
        local rp = remotePlayers[idx]; if rp then rp.dir = dir end
    elseif id == P.S_PLAYER_LEFT then
        local li = b:readInt32()
        remotePlayers[li] = nil
        domains[li] = nil -- a anim de domínio de quem saiu não fica presa na tela
        TargetClearIf(li) -- alvo explícito não fica preso em quem saiu
        local prefix = tostring(li) .. ":"
        for key in pairs(PersistAnims) do
            if key:sub(1, #prefix) == prefix then PersistAnims[key] = nil end
        end
    elseif id == P.S_VITALS then
        vit.hp, vit.maxHp = b:readInt32(), b:readInt32()
        vit.mp, vit.maxMp = b:readInt32(), b:readInt32()
        vit.level, vit.exp, vit.nextExp = b:readInt32(), b:readInt32(), b:readInt32()
        if b:remaining() >= 8 then
            vit.ear, vit.maxEar = b:readInt32(), b:readInt32()
        end
    elseif id == P.S_NPC_DATA then
        npcs = {}
        local n = b:readInt32()
        for _ = 1, n do
            local slot = b:readInt32()
            local sprite = b:readInt32()
            local name = b:readString()
            local x, y, dir = b:readInt32(), b:readInt32(), b:readByte()
            local hp, maxHp = b:readInt32(), b:readInt32()
            local e = Player.new(sprite, name)
            e:setXY(x, y, dir); e.hp, e.maxHp = hp, maxHp
            npcs[slot] = e
        end
    elseif id == P.S_NPC_MOVE then
        local slot = b:readInt32()
        local x, y, dir = b:readInt32(), b:readInt32(), b:readByte()
        local e = npcs[slot]; if e then e:serverMove(x, y, dir) end
    elseif id == P.S_NPC_VITALS then
        local slot = b:readInt32()
        local hp, maxHp = b:readInt32(), b:readInt32()
        local e = npcs[slot]; if e then e.hp, e.maxHp = hp, maxHp end
    elseif id == P.S_NPC_DEAD then
        local slot = b:readInt32()
        npcs[slot] = nil
        TargetClearIf(-slot) -- o slot respawna: solta o alvo p/ não acertar o errado
    elseif id == P.S_ATTACK then
        local typ, idx = b:readByte(), b:readInt32()
        if typ == 1 then local e = npcs[idx]; if e then e:startAttack() end
        elseif idx ~= myIndex then local e = remotePlayers[idx]; if e then e:startAttack() end end
        Audio.playSound("Ataque1") -- som de golpe
    elseif id == P.S_PLAYER_VITALS then
        local idx = b:readInt32()
        local hp, maxHp = b:readInt32(), b:readInt32()
        local e = remotePlayers[idx]; if e then e.hp, e.maxHp = hp, maxHp end
    elseif id == P.S_ACTION_MSG then
        local txt = b:readString()
        local x, y, cor = b:readInt32(), b:readInt32(), b:readInt32()
        local kind = b:readByte()
        Floaters.add(txt, x, y, cor, kind)
    elseif id == P.S_ITEM_DEFS then
        local n = b:readInt32(); local list = {}
        for _ = 1, n do local d = ItemEditor.readDef(b); list[d.num] = d end
        ItemDB.setAll(list)
        itemEditor:setDefs(list)
    elseif id == P.S_SHOP_DEFS then
        shopEditor:onDefs(b)
        require("src.shopdb").setAll(shopEditor.defs) -- catálogo global p/ o seletor do editor de mapa
    elseif id == P.S_OPEN_SHOP then
        local num = b:readInt32()
        local name = b:readString()
        local buyRate = b:readInt32()
        local nt = b:readInt32()
        local trades = {}
        for _ = 1, nt do
            trades[#trades + 1] = { item = b:readInt32(), itemValue = b:readInt32(), costItem = b:readInt32(), costValue = b:readInt32() }
        end
        shop:open(num, name, buyRate, trades)
    elseif id == P.S_CLOSE_SHOP then
        shop.visible = false
    elseif id == P.S_SPELLS then
        -- lista de técnicas inatas aprendidas; a hotbar vem do S_HOTBAR, mas a árvore
        -- marca quais spells o personagem conhece.
        local n = b:readInt32()
        local list = {}
        for _ = 1, n do
            list[#list + 1] = {
                num = b:readInt32(),
                name = b:readString(),
                icon = b:readInt32(),
                mpCost = b:readInt32(),
                cdTime = b:readInt32(),
                type = b:readByte(),
                recastTele = b:readByte(),
            }
        end
        special.skillTree:setKnown(list)
        hotbar:setSpells(list)
    elseif id == P.S_HOTBAR then
        local list = {}
        for i = 1, 12 do list[i] = { type = b:readByte(), num = b:readInt32() } end
        hotbar:setSlots(list)
    elseif id == P.S_SPELL_CAST then
        local caster = b:readInt32()
        b:readInt32() -- spellNum
        local x, y, typ = b:readInt32(), b:readInt32(), b:readByte()
        local spellAnim = b:readInt32()
        local castAnim = b:readInt32()
        addFx(x, y, typ, spellAnim) -- efeito no ponto de impacto
        if castAnim > 0 then         -- e a animação de conjuração no caster
            local cx, cy = casterPos(caster)
            if cx then addFx(cx, cy, typ, castAnim) end
        end
    elseif id == P.S_DOMAIN_START then
        local caster = b:readInt32()
        local anim = b:readInt32()
        local place = b:readByte()
        local offX, offY = b:readInt32(), b:readInt32()
        local scale = b:readInt32()
        local durMs = b:readInt32()
        local finalAnim = b:readInt32()
        local fixed = b:readByte()
        local ax, ay = b:readInt32(), b:readInt32()
        domains[caster] = { anim = anim, finalAnim = finalAnim, mainDur = Anim.duration(anim),
            place = place, offX = offX, offY = offY, fixed = (fixed ~= 0), ax = ax, ay = ay,
            scale = (scale > 0 and scale or 100) / 100, t = 0, dur = durMs / 1000 + 1 }
    elseif id == P.S_DOMAIN_END then
        domains[b:readInt32()] = nil
    elseif id == P.S_SPELL_PERSIST_START then
        local owner = b:readInt32()
        local spell = b:readInt32()
        local anim = b:readInt32()
        local place = b:readByte()
        local offX, offY = b:readInt32(), b:readInt32()
        local scale = b:readInt32()
        local durMs = b:readInt32()
        local finalAnim = b:readInt32()
        local fixed = b:readByte()
        local ax, ay = b:readInt32(), b:readInt32()
        PersistAnims[tostring(owner) .. ":" .. tostring(spell)] = { owner = owner, spell = spell, anim = anim,
            finalAnim = finalAnim, mainDur = Anim.duration(anim), place = place, offX = offX, offY = offY,
            fixed = (fixed ~= 0), ax = ax, ay = ay, scale = (scale > 0 and scale or 100) / 100,
            t = 0, dur = durMs / 1000 + 1 }
    elseif id == P.S_SPELL_PERSIST_END then
        local owner, spell = b:readInt32(), b:readInt32()
        PersistAnims[tostring(owner) .. ":" .. tostring(spell)] = nil
    elseif id == P.S_CAST_BAR then
        local dur = b:readInt32()
        local nm = b:readString()
        CastBar = dur > 0 and { name = nm, t = 0, dur = dur / 1000 } or nil
    elseif id == P.S_SLOWED then
        -- aura Mugen: o servidor manda o % de desaceleração atual (0 = normal)
        player.slowPct = b:readInt32()
    elseif id == P.S_WEATHER_DEFS then
        -- catálogo de climas customizados: alimenta o clima do mapa e o editor
        local n = b:readInt32()
        local list, byNum = {}, {}
        for _ = 1, n do
            local d = require("src.weathereditor").readDef(b)
            list[#list + 1] = d
            byNum[d.num] = d
        end
        require("src.weather").setDefs(list)
        if special.weatherEditor then special.weatherEditor:setDefs(byNum) end
    elseif id == P.S_DOMAIN_EXTEND then
        -- embate congela a contagem no servidor: renova a validade local da anim
        -- sem resetar o tempo (a permanência não pisca nem some no desempate)
        local di, rem = b:readInt32(), b:readInt32()
        local dom = domains[di]
        if dom then dom.dur = (dom.t or 0) + rem / 1000 + 1 end
    elseif id == P.S_DOMAIN_CLASH then
        -- colisão de domínios: 2+ donos ativos no mapa → tela dividida
        -- (require inline: referenciar o local Render aqui estouraria o limite
        -- de 60 upvalues desta função; mesmo truque do src.weather)
        local n = b:readInt32()
        local list = {}
        for _ = 1, n do
            list[#list + 1] = { idx = b:readInt32(), name = b:readString(), mapNum = b:readInt32() }
        end
        require("src.render").setDomainClash(list)
    elseif id == P.S_MAP_PREVIEW then
        -- arena de domínio p/ a tela dividida (só cenário; NÃO troca o mapa atual)
        local num, pm = MapData.read(b)
        require("src.render").setPreviewMap(num, pm)
    elseif id == P.S_DOMAIN_DUEL then
        -- embate de domínios (empate): barra de consumo de EA
        if b:readByte() == 0 then
            require("src.render").setDomainDuel(nil)
        else
            require("src.render").setDomainDuel({
                aIdx = b:readInt32(), aName = b:readString(), aMp = b:readInt32(),
                bIdx = b:readInt32(), bName = b:readString(), bMp = b:readInt32(),
            })
        end
    elseif id == P.S_ANIM_ON_ENTITY then
        local idx, anim = b:readInt32(), b:readInt32()
        addFxOn(idx, anim) -- anim de tick que segue a entidade
    elseif id == P.S_PROJECTILE then
        local pid = b:readInt32()
        b:readInt32() -- ownerIdx (não usado: o projétil já vem com origem/direção)
        b:readInt32() -- spellNum
        local sx, sy = b:readInt32(), b:readInt32()
        local dir = b:readByte()
        local rng = b:readInt32()
        local speedMs = b:readInt32()
        local anim = b:readInt32()
        local speed = (speedMs > 0 and speedMs or 90) / 1000
        -- interpola o voo localmente; o servidor manda S_PROJECTILE_END p/ corrigir
        -- onde ele realmente parou (acerto antes do alcance) e tocar o impacto.
        projectiles[pid] = { x = sx, y = sy, dir = dir, range = rng, speed = speed,
            anim = anim, t = 0, maxT = (rng + 1) * speed }
    elseif id == P.S_PROJECTILE_END then
        local pid = b:readInt32()
        local hx, hy = b:readInt32(), b:readInt32()
        local hit = b:readByte()
        local pr = projectiles[pid]
        if pr then
            if hit ~= 0 and pr.anim and pr.anim > 0 then addFx(hx, hy, 0, pr.anim) end
            projectiles[pid] = nil
        end
    elseif id == P.S_STUNNED then
        local durMs = b:readInt32()
        stunUntil = love.timer.getTime() + durMs / 1000
    elseif id == P.S_SAY then
        local idx = b:readInt32(); local text = b:readString(); local durMs = b:readInt32()
        bubbles[idx] = { text = text, t = 0, dur = (durMs > 0 and durMs / 1000 or 2) }
    elseif id == P.S_ANIM_DEFS then
        local n = b:readInt32(); local list = {}
        for _ = 1, n do local d = AnimEditor.readDef(b); list[d.num] = d end
        Anim.setDefs(list)
        animEditor:setDefs(list)
    elseif id == P.S_SPRITE_DEFS then
        local n = b:readInt32(); local list = {}
        for _ = 1, n do local d = SpriteEditor.readDef(b); list[d.num] = d end
        Sprite.setDefs(list)
        spriteEditor:setDefs(list)
    elseif id == P.S_INVENTORY then
        local n = b:readInt32(); local list = {}
        for i = 1, n do list[i] = { num = b:readInt32(), value = b:readInt32() } end
        inventory:setAll(list)
    elseif id == P.S_INV_SLOT then
        local idx = b:readInt32(); local num = b:readInt32(); local val = b:readInt32()
        inventory:setSlot(idx + 1, num, val) -- servidor 0-based -> Lua 1-based
    elseif id == P.S_MAP_ITEMS then
        groundItems = {}
        local n = b:readInt32()
        for _ = 1, n do
            local slot = b:readInt32()
            groundItems[slot] = { num = b:readInt32(), value = b:readInt32(), x = b:readInt32(), y = b:readInt32() }
        end
    elseif id == P.S_MAP_ITEM_SPAWN then
        local slot = b:readInt32()
        groundItems[slot] = { num = b:readInt32(), value = b:readInt32(), x = b:readInt32(), y = b:readInt32() }
    elseif id == P.S_MAP_ITEM_REMOVE then
        groundItems[b:readInt32()] = nil
    elseif id == P.S_WORN_EQ then
        -- pacote vem [armor, weapon, helmet, shield]; guardamos na ordem ENUM
        -- (Weapon, Armor, Helmet, Shield) p/ casar com os rótulos e o C_UNEQUIP.
        local armor = b:readInt32()
        local weapon = b:readInt32()
        local helmet = b:readInt32()
        local shield = b:readInt32()
        equipment.slots[1] = weapon -- enum 0
        equipment.slots[2] = armor  -- enum 1
        equipment.slots[3] = helmet -- enum 2
        equipment.slots[4] = shield -- enum 3
        player.equip = { armor, weapon, helmet, shield } -- p/ render do paperdoll
    elseif id == P.S_MAP_WORN_EQ then
        local idx = b:readInt32()
        local rp = remotePlayers[idx]
        if rp then
            rp.equip = { b:readInt32(), b:readInt32(), b:readInt32(), b:readInt32() }
        else
            b:readInt32(); b:readInt32(); b:readInt32(); b:readInt32() -- skip
        end
    elseif id == P.S_STATS then
        for i = 1, 5 do equipment.stats[i] = b:readInt32() end
        equipment.points = b:readInt32()
        -- pontos alocados direto em HP/EA/refinamento (linhas 6-8 do painel)
        equipment.stats[6] = b:readInt32()
        equipment.stats[7] = b:readInt32()
        equipment.stats[8] = b:readInt32()
        if b:remaining() >= 4 then equipment.stats[9] = b:readInt32() end
    elseif id == P.S_CHAR_INFO then
        local ci = { access = b:readByte(), rank = b:readByte(), vila = b:readByte() }
        ci.pk = (b:readByte() ~= 0)
        ci.pvpWins, ci.pvpLosses, ci.vipDays = b:readInt32(), b:readInt32(), b:readInt32()
        ci.elements = {}
        for i = 1, 5 do ci.elements[i] = b:readByte() end
        ci.org = b:readByte(); ci.orgAccess = b:readByte()
        Nip.setCharInfo(ci)
    elseif id == P.S_TOPS then
        local kind = b:readByte()
        local n = b:readInt32()
        local list = {}
        for _ = 1, n do
            list[#list + 1] = { name = b:readString(), level = b:readInt32(),
                vila = b:readByte(), rank = b:readByte(), score = b:readInt32() }
        end
        tops:setData(kind, list)
    elseif id == P.S_QUEST_DEFS then
        local n = b:readInt32()
        local defs = {}
        for _ = 1, n do local d = Quest.readDef(b); defs[d.num] = d end
        Quest.setDefs(defs)
        questEditor:setDefs(defs)
    elseif id == P.S_QUEST_LOG then
        local n = b:readInt32()
        local logl = {}
        for _ = 1, n do
            local q = { num = b:readInt32(), done = (b:readByte() ~= 0), progress = {} }
            for i = 1, Quest.MAX_TASKS do q.progress[i] = b:readInt32() end
            logl[#logl + 1] = q
        end
        Quest.setLog(logl)
    elseif id == P.S_QUEST_OFFER then
        local num, name = b:readInt32(), b:readString()
        local desc, msg = b:readString(), b:readString()
        questOffer:set(num, name, desc, msg)
    elseif id == P.S_TRANSFORM_DEFS then
        local n = b:readInt32(); local defs = {}
        for _ = 1, n do local d = Special.readTransform(b); defs[#defs + 1] = d end
        special:setTransforms(defs)
    elseif id == P.S_SUMMON_DEFS then
        local n = b:readInt32(); local defs = {}
        for _ = 1, n do local d = Special.readSummon(b); defs[#defs + 1] = d end
        special:setSummons(defs)
    elseif id == P.S_DOJUTSU_DEFS then
        local n = b:readInt32(); local defs, byNum = {}, {}
        for _ = 1, n do local d = Special.readDojutsu(b); defs[#defs + 1] = d; byNum[d.num] = d end
        special:setDojutsus(defs)
        dojutsuEditor:setDefs(byNum)
    elseif id == P.S_PASSIVE_DEFS then
        local Passive = require("src.passive")
        local n = b:readInt32(); local defs, byNum = {}, {}
        for _ = 1, n do local d = Passive.readDef(b); defs[#defs + 1] = d; byNum[d.num] = d end
        Passive.setDefs(byNum)
        if special.passiveEditor then special.passiveEditor:setDefs(byNum) end
    elseif id == P.S_PASSIVES then
        local points, n = b:readInt32(), b:readInt32()
        local allocs = {}
        for _ = 1, n do
            allocs[#allocs + 1] = { num = b:readInt32(), rank = b:readInt32(), spellNum = b:readInt32() }
        end
        require("src.passive").setState(points, allocs)
    elseif id == P.S_MAP_SAVED then
        editor.status = ("Mapa %d salvo!"):format(b:readInt32()); setToast("Mapa salvo!")
    elseif id == P.S_BANK then
        local n = b:readInt32(); local list = {}
        for i = 1, n do list[i] = { num = b:readInt32(), value = b:readInt32() } end
        bank:setAll(list); bank.visible = true
    elseif id == P.S_CLOSE_BANK then
        bank.visible = false
    elseif id == P.S_CHAT then
        local channel = b:readByte()
        local name = b:readString()
        local msg = b:readString()
        if channel == 4 then lastWhisper = name end -- sussurro recebido: guarda p/ /r
        chat:add(channel, name, msg)
    elseif id == P.S_FRIENDS then
        local n = b:readInt32(); local list = {}
        for i = 1, n do
            list[i] = { name = b:readString(), online = b:readByte() ~= 0, map = b:readInt32() }
        end
        friends:setList(list)
    elseif id == P.S_PARTY then
        local n = b:readInt32(); local list = {}
        for i = 1, n do
            list[i] = { idx = b:readInt32(), name = b:readString(), hp = b:readInt32(), maxHp = b:readInt32(), level = b:readInt32() }
        end
        party:setMembers(list)
    elseif id == P.S_PARTY_INVITE then
        local fromIdx = b:readInt32(); local fromName = b:readString()
        party:setInvite(fromIdx, fromName)
    elseif id == P.S_PARTY_CLEAR then
        party:clear()
    elseif id == P.S_TRADE_REQUEST then
        local fromIdx = b:readInt32(); local fromName = b:readString()
        trade.req = { idx = fromIdx, name = fromName }
        chat:add(2, "", fromName .. " quer negociar. Aperte T para aceitar.")
    elseif id == P.S_TRADE_OPEN then
        trade.req = nil
        trade:open(b:readString())
    elseif id == P.S_TRADE_UPDATE then
        local function readOffer()
            local n = b:readInt32(); local list = {}
            for i = 1, n do list[i] = { num = b:readInt32(), value = b:readInt32() } end
            return list
        end
        local mine = readOffer(); local theirs = readOffer()
        trade:update(mine, theirs, b:readByte() ~= 0, b:readByte() ~= 0)
    elseif id == P.S_TRADE_CLOSE then
        trade:close()
    elseif id == P.S_ALERT then
        local msg = b:readString()
        if screen == "menu" then menu:setMessage(msg) else status = "[Servidor] " .. msg end
    end
end

----------------------------------------------------------------------
local function pickEditor(id)
    if id == "map" then
        mode = "editor"; editor:buildUI()
        send(P.C_REQUEST_ITEMS); send(P.C_REQUEST_NPCS); send(P.C_REQUEST_SPELLS)
        send(P.C_REQUEST_SHOPS); send(P.C_REQUEST_RESOURCES)
    elseif id == "npc" then mode = "npc"; send(P.C_REQUEST_NPCS); send(P.C_REQUEST_ITEMS); send(P.C_REQUEST_SPELLS); send(P.C_REQUEST_SHOPS)
    elseif id == "item" then mode = "item"; send(P.C_REQUEST_ITEMS); send(P.C_REQUEST_SPELLS)
    elseif id == "spell" then mode = "spell"; send(P.C_REQUEST_SPELLS)
    elseif id == "animation" then mode = "anim"; send(P.C_REQUEST_ANIMS)
    elseif id == "shop" then mode = "shop"; send(P.C_REQUEST_SHOPS); send(P.C_REQUEST_ITEMS)
    elseif id == "sprite" then mode = "sprite"; send(P.C_REQUEST_SPRITES)
    elseif id == "quest" then mode = "quest"; send(P.C_REQUEST_QUESTS); send(P.C_REQUEST_NPCS); send(P.C_REQUEST_ITEMS); send(P.C_REQUEST_SPELLS)
    elseif id == "class" then mode = "class"; send(P.C_REQUEST_CLASSES)
    elseif id == "clan" then mode = "clan"; send(P.C_REQUEST_CLANS)
    elseif id == "dojutsu" then mode = "dojutsu"; send(P.C_REQUEST_DOJUTSUS); send(P.C_REQUEST_ITEMS); send(P.C_REQUEST_SPELLS)
    elseif id == "passive" then mode = "passive"; send(P.C_REQUEST_PASSIVES); send(P.C_REQUEST_SPELLS)
    elseif id == "weather" then mode = "weather"; send(P.C_REQUEST_WEATHERS)
    elseif id == "aihelp" then mode = "aihelp"
    elseif id == "resource" then mode = "resource"; send(P.C_REQUEST_RESOURCES); send(P.C_REQUEST_ITEMS)
    elseif id == "craftedit" then mode = "craftedit"; send(P.C_REQUEST_CRAFTS); send(P.C_REQUEST_ITEMS)
    else setToast(("Editor de %s: em breve"):format(id)); mode = "game" end
end

-- comandos de chat (slash). Admin gated no servidor por access level; comandos
-- que miram outro jogador usam o alvo selecionado (clique num player). Retorna
-- true se consumiu o texto como comando.
local function runCommand(txt)
    local cmd, rest = txt:match("^/(%S+)%s*(.*)$")
    if not cmd then return false end
    cmd = cmd:lower()
    local function info(m) chat:add(2, "", m) end
    -- build de jogo: comandos de admin nem chegam ao servidor (que também recusa)
    local adminCmds = { god = true, invis = true, setorg = true, spawn = true, warp = true,
        kick = true, access = true, rank = true, vila = true, element = true, vip = true }
    if adminCmds[cmd] and require("src.build").GAME then
        info("Comando indisponível.")
        return true
    end
    if cmd == "tops" then tops:open(); return true
    elseif cmd == "pk" then sendTogglePK(); return true
    elseif cmd == "help" then
        info("Comandos: /tops /pk /desafio /aceitar /recusar /w <nome> <msg> /r /amigo /ignore /unignore | org: /o <msg> /org /orgconvite /orgaceitar /sairorg")
        if not require("src.build").GAME then
            info("admin: /spawn <item> [qtd] /warp <mapa> /kick /access N /rank N /vila N /element N /vip <dias> /setorg N /god /invis")
        end
        return true
    elseif cmd == "w" or cmd == "tell" or cmd == "sussurro" or cmd == "msg" then
        local who, m = rest:match("^(%S+)%s+(.*)$")
        if who and m and m ~= "" then sendPrivate(who, m)
        else info("uso: /w <nome> <mensagem>") end
        return true
    elseif cmd == "r" or cmd == "reply" then
        if lastWhisper and rest ~= "" then sendPrivate(lastWhisper, rest)
        else info("ninguém para responder (ou mensagem vazia)") end
        return true
    elseif cmd == "amigo" or cmd == "addfriend" then
        if rest ~= "" then sendFriend(0, rest) else info("uso: /amigo <nome>") end
        return true
    elseif cmd == "ignore" or cmd == "ignorar" then
        if rest ~= "" then sendIgnore(0, rest) else info("uso: /ignore <nome>") end
        return true
    elseif cmd == "unignore" or cmd == "designorar" then
        if rest ~= "" then sendIgnore(1, rest) else info("uso: /unignore <nome>") end
        return true
    elseif cmd == "god" or cmd == "invis" then
        local act = (cmd == "god") and P.ADM_GOD or P.ADM_INVIS
        sendAdmin(act, targetIdx > 0 and targetIdx or 0, 0, "") -- alvo selecionado ou você
        return true
    elseif cmd == "org" then -- mostra sua organização
        local o = Nip.char.org or 0
        if o > 0 then info("Org: " .. Nip.orgName(o) .. ((Nip.char.orgAccess or 0) >= 1 and " (você é líder)" or ""))
        else info("Você não está em nenhuma organização.") end
        return true
    elseif cmd == "desafio" or cmd == "duelo" or cmd == "desafiar" then
        if targetIdx > 0 then sendDuel(0, targetIdx) else info("selecione um jogador (clique nele) e use /desafio") end
        return true
    elseif cmd == "aceitar" then sendDuel(1, 0); return true
    elseif cmd == "recusar" then sendDuel(2, 0); return true
    elseif cmd == "sairorg" then sendOrg(0, ""); return true
    elseif cmd == "orgconvite" or cmd == "orginvite" then
        if rest ~= "" then sendOrg(1, rest) else info("uso: /orgconvite <nome>") end
        return true
    elseif cmd == "orgaceitar" then sendOrg(2, ""); return true
    elseif cmd == "setorg" then -- admin: define a org do alvo selecionado
        local v = tonumber(rest)
        if not v then info("uso: /setorg <numero> (no jogador selecionado)"); return true end
        if targetIdx <= 0 then info("selecione um jogador primeiro"); return true end
        sendAdmin(P.ADM_SET_ORG, targetIdx, v, "")
        return true
    elseif cmd == "spawn" then
        local item, qty = rest:match("^(%d+)%s*(%d*)$")
        if item then sendAdmin(P.ADM_SPAWN_ITEM, tonumber(item), tonumber(qty) or 1, "")
        else info("uso: /spawn <itemNum> [qtd]") end
        return true
    elseif cmd == "warp" then
        local m = tonumber(rest)
        if m then sendAdmin(P.ADM_WARP_ME_TO, m, 0, "") else info("uso: /warp <mapa>") end
        return true
    elseif cmd == "kick" then
        if targetIdx > 0 then sendAdmin(P.ADM_KICK, targetIdx, 0, "")
        else info("selecione um jogador (clique nele) e use /kick") end
        return true
    elseif cmd == "access" or cmd == "rank" or cmd == "vila" or cmd == "element" or cmd == "vip" then
        local v = tonumber(rest)
        if not v then info("uso: /" .. cmd .. " <numero> (no jogador selecionado)"); return true end
        if targetIdx <= 0 then info("selecione um jogador (clique nele) primeiro"); return true end
        local act = (cmd == "access" and P.ADM_SET_ACCESS) or (cmd == "rank" and P.ADM_SET_RANK)
            or (cmd == "vila" and P.ADM_SET_VILA) or (cmd == "element" and P.ADM_SET_ELEMENT) or P.ADM_SET_VIP
        sendAdmin(act, targetIdx, v, "")
        return true
    end
    info("comando desconhecido: /" .. cmd .. " (tente /help)")
    return true
end

-- teleporte de admin: warpa o player p/ o mapa escolhido e fecha o menu
local function adminWarp(num)
    warpMap(num)
    setToast("Teleportando para o mapa " .. num)
    mode = "game"
end

-- troca a sprite do próprio player (o servidor avisa o mapa e persiste) e fecha o menu
local function adminSetSprite(num)
    sendSetSprite(num)
    setToast("Trocando sprite para " .. num)
    mode = "game"
end

-- agrupa os callbacks de rede/editores numa tabela só, p/ não estourar o limite
-- de upvalues do love.load (Lua 5.1 = máx 60 por função).
local api = {
    saveMap = saveMap, warp = warpMap, pickEditor = pickEditor,
    saveNpc = sendSaveNpc, saveItem = sendSaveItem, saveSpell = sendSaveSpell,
    saveAnim = sendSaveAnim, saveShop = sendSaveShop, saveSprite = sendSaveSprite,
    useStatPoint = sendUseStatPoint, cast = sendCastSpell,
    buy = sendBuy, sell = sendSell, closeShop = sendCloseShop,
    deposit = sendDeposit, withdraw = sendWithdraw, closeBank = sendCloseBank,
    login = sendLogin, register = sendRegister, guest = sendGuest, addChar = sendAddChar,
    chat = sendChat, pInvite = sendPartyInvite, pAccept = sendPartyAccept,
    pDecline = sendPartyDecline, pLeave = sendPartyLeave,
    tAdd = sendTradeAdd, tRemove = sendTradeRemove, tConfirm = sendTradeConfirm, tCancel = sendTradeCancel,
    moveInv = sendMoveInv, equip = sendEquip, unequip = sendUnequip, useItem = sendUseItem,
    dropItem = sendDropItem, hotbarAssign = sendHotbarChange, requestSpells = function() send(P.C_REQUEST_SPELLS) end,
    requestPassives = function() send(P.C_REQUEST_PASSIVES) end,
    allocPassive = function(num, spellNum) send(P.C_ALLOC_PASSIVE, function(b) b:writeInt32(num); b:writeInt32(spellNum or 0) end) end,
    resetPassives = function() send(P.C_RESET_PASSIVES) end,
    savePassive = function(def) send(P.C_SAVE_PASSIVE, function(b) require("src.passive").writeDef(b, def) end) end,
    transform = sendTransform, summon = sendSummon, dojutsu = sendDojutsu,
}

-- cria os painéis "extras" (chat/tops/quest) fora do love.load: cada função tem
-- seu próprio limite de 60 upvalues (Lua 5.1), então isso evita estourar o do load.
local function createExtraUI()
    chat = Chat.new({ send = api.chat, command = runCommand })
    tops = Nip.Tops.new({ request = sendReqTops })
    questLog = Quest.Log.new({})
    questOffer = Quest.Offer.new({ accept = sendQuestAccept })
    questEditor = QuestEditor.new({ saveQuest = sendSaveQuest })
    classEditor = ClassEditor.new({ saveClass = sendSaveClass })
    require("src.clandb").editor = require("src.claneditor").new({
        saveClan = function(def) send(P.C_SAVE_CLAN, function(b) require("src.claneditor").writeDef(b, def) end) end,
    })
    dojutsuEditor = require("src.dojutsueditor").new({
        saveDojutsu = function(def) send(P.C_SAVE_DOJUTSU, function(b) require("src.special").writeDojutsu(b, def) end) end,
    })
    special = Special.new({ transform = sendTransform, summon = sendSummon, dojutsu = sendDojutsu })
    special.passiveEditor = require("src.passiveeditor").new({ savePassive = api.savePassive })
    special.weatherEditor = require("src.weathereditor").new({
        saveWeather = function(def)
            send(P.C_SAVE_WEATHER, function(b) require("src.weathereditor").writeDef(b, def) end)
        end,
    })
    special.aiHelp = require("src.aihelp").new({
        close = function()
            mode = "game"
            setToast("AI Helper em segundo plano.")
        end,
        notify = function(msg)
            setToast(msg)
        end,
    })
    special.skillTree = require("src.skilltree").new()
    special.playerPanel = require("src.playerpanel").new({
        inventory = inventory,
        equipment = equipment,
        hotbar = hotbar,
        special = special,
        skillTree = special.skillTree,
        state = function()
            return { vit = vit, player = player, char = Nip.char }
        end,
        actions = {
            useStatPoint = api.useStatPoint,
            moveInv = api.moveInv,
            equip = api.equip,
            unequip = api.unequip,
            useItem = api.useItem,
            dropItem = api.dropItem,
            hotbarAssign = api.hotbarAssign,
            requestSpells = api.requestSpells,
            requestPassives = api.requestPassives,
            allocPassive = api.allocPassive,
            resetPassives = api.resetPassives,
            transform = api.transform,
            summon = api.summon,
            dojutsu = api.dojutsu,
        },
    })
    resourceEditor = ResourceEditor.new({ saveResource = sendSaveResource })
    craftEditor = CraftEditor.new({ saveCraft = sendSaveCraft })
    craft = Craft.new({ craft = sendCraft })
    friends = Friends.new({
        add = function(name) sendFriend(0, name) end,
        remove = function(name) sendFriend(1, name) end,
        request = function() sendFriend(2, "") end,
        whisper = function(name)
            friends:close()
            chat.active = true
            chat.input = "/w " .. name .. " "
        end,
    })
end

function love.load()
    love.graphics.setDefaultFilter("nearest", "nearest")
    love.keyboard.setKeyRepeat(true)
    font = require("src.skin").init(); love.graphics.setFont(font)
    Gfx.init()
    Audio.init()
    local ent = tonumber((tostring({}):match("0x(%x+)")) or "0", 16) or 0
    love.math.setRandomSeed(os.time() + (ent % 100000))

    camera = Camera.new()
    player = Player.new(1, "")
    mapprops = MapProps.new()
    editor = Editor.new({
        saveMap = api.saveMap, warp = api.warp,
        openProps = function(m) mapprops:open(m, function() editor:buildUI() end) end,
    })
    adminmenu = AdminMenu.new(api.pickEditor, adminWarp, adminSetSprite, function()
        return player and player.sprite or 1
    end)
    npcEditor = NpcEditor.new({ saveNpc = api.saveNpc })
    itemEditor = ItemEditor.new({ saveItem = api.saveItem })
    inventory = Inventory.new()
    equipment = Equipment.new({ useStatPoint = api.useStatPoint }, inventory)
    spellEditor = SpellEditor.new({ saveSpell = api.saveSpell })
    hotbar = Hotbar.new({ use = sendHotbarUse, assign = sendHotbarChange })
    animEditor = AnimEditor.new({ saveAnim = api.saveAnim })
    spriteEditor = SpriteEditor.new({ saveSprite = api.saveSprite })
    shopEditor = ShopEditor.new({ saveShop = api.saveShop })
    shop = Shop.new({ buy = api.buy, sell = api.sell, close = api.closeShop }, inventory)
    bank = Bank.new({ deposit = api.deposit, withdraw = api.withdraw, close = api.closeBank }, inventory)
    createExtraUI() -- chat, tops, quest log/offer/editor (fora do load por upvalues)
    party = Party.new({ invite = api.pInvite, accept = api.pAccept, decline = api.pDecline, leave = api.pLeave })
    trade = Trade.new({ add = api.tAdd, remove = api.tRemove, confirm = api.tConfirm, cancel = api.tCancel }, inventory)
    if os.getenv("MUGETSU_OPEN_INV") then inventory.visible = true; equipment.visible = true end
    menu = Menu.new({ login = api.login, register = api.register, guest = api.guest, addChar = api.addChar })

    Net.onMessage = onMessage
    local ok, err = Net.connect(require("src.config").host, require("src.config").port)
    if ok then
        connState = "online"; screen = "menu"
    else
        connState = "offline"; screen = "play"; mode = "game"
        applyMap(1, MapData.blank(39, 21))
        setToast("OFFLINE — editando localmente (F2 não salva).")
    end
    -- atalhos de debug
    if os.getenv("MUGETSU_START_EDITOR") then startMode = "editor"
    elseif os.getenv("MUGETSU_START_NPC") then startMode = "npc"
    elseif os.getenv("MUGETSU_START_ITEM") then startMode = "item"
    elseif os.getenv("MUGETSU_START_SPELL") then startMode = "spell"
    elseif os.getenv("MUGETSU_START_ANIM") then startMode = "anim"
    elseif os.getenv("MUGETSU_START_SHOP") then startMode = "shop"
    elseif os.getenv("MUGETSU_START_SPRITE") then startMode = "sprite" end
    -- auto-entrar como convidado (testes/2º cliente): nome e sprite via env
    local guestName = os.getenv("MUGETSU_NAME"); if not guestName or guestName == "" then guestName = "Tester" end
    local guestSprite = tonumber(os.getenv("MUGETSU_SPRITE") or "") or 1
    if ok and (os.getenv("MUGETSU_GUEST") or startMode) then sendGuest(guestName, guestSprite) end
end

----------------------------------------------------------------------
local function isStunned() return love.timer.getTime() < stunUntil end

local function gameInputDir()
    if isStunned() then return nil end -- atordoado: não anda (servidor também rejeita)
    local k = love.keyboard
    if k.isDown("up","w") then return Player.DIR.UP end
    if k.isDown("down","s") then return Player.DIR.DOWN end
    if k.isDown("left","a") then return Player.DIR.LEFT end
    if k.isDown("right","d") then return Player.DIR.RIGHT end
    return nil
end

function love.update(dt)
    Net.update()
    if special and special.aiHelp then special.aiHelp:update(dt) end
    Render.update(dt)
    local Weather = require("src.weather")
    local slices = mode ~= "editor" and Render.clashSlices() or nil
    if map and slices then
        local w, h = love.graphics.getDimensions()
        local n = #slices
        for i, sl in ipairs(slices) do
            local sw = math.ceil(w / n)
            local am = Render.previewMap(sl.mapNum) or map
            Weather.updateArea(dt, am.weather or 0, "clash:" .. tostring(sl.idx) .. ":" .. tostring(sl.mapNum), sw, h)
        end
    else
        Weather.update(dt, map and map.weather or 0)
    end
    Floaters.update(dt)
    for i = #spellFx, 1, -1 do
        spellFx[i].t = spellFx[i].t + dt
        if spellFx[i].t > (spellFx[i].dur or 0.5) then table.remove(spellFx, i) end
    end
    -- projéteis em voo: avança o relógio; o S_PROJECTILE_END normalmente os remove,
    -- mas maxT é uma rede de segurança caso o pacote de fim se perca.
    for pid, pr in pairs(projectiles) do
        pr.t = pr.t + dt
        if pr.t > (pr.maxT or 1) then projectiles[pid] = nil end
    end
    -- domínios: avança o relógio; some por timeout de segurança ou se o dono saiu
    for idx, dom in pairs(domains) do
        dom.t = dom.t + dt
        if dom.t > (dom.dur or 9) or not casterEntity(idx) then domains[idx] = nil end
    end
    -- visuais persistentes de técnicas: usam o mesmo posicionamento da aba Domínio,
    -- mas não interferem no domínio real ativo do player.
    for key, fx in pairs(PersistAnims) do
        fx.t = fx.t + dt
        if fx.t > (fx.dur or 9) or not casterEntity(fx.owner) then PersistAnims[key] = nil end
    end
    -- barra de cast: enche até a duração e some
    if CastBar then
        CastBar.t = CastBar.t + dt
        if CastBar.t >= (CastBar.dur or 0) then CastBar = nil end
    end
    -- balões de fala: avança e remove ao expirar (ou se o dono saiu)
    for idx, bub in pairs(bubbles) do
        bub.t = bub.t + dt
        if bub.t > (bub.dur or 2) or not casterEntity(idx) then bubbles[idx] = nil end
    end
    if toastT > 0 then toastT = toastT - dt end
    if screen ~= "play" or not map then return end
    local w, h = love.graphics.getDimensions()

    if mode == "game" then
        local dir = (not chat.active and not friends.visible) and gameInputDir() or nil
        if dir and not player.moving then
            local nx, ny = player:targetTile(dir)
            local inb = nx >= 0 and ny >= 0 and nx <= map.maxX and ny <= map.maxY
            local tile = inb and map.tiles[nx][ny] or nil
            local isWarp = tile and tile.type == MapData.ATTR.WARP
            if (not inb) or isWarp then
                player.dir = dir; sendMove(dir)
            elseif resBlocked[nx .. "," .. ny] then
                player.dir = dir; sendDir(dir) -- recurso (stamp) bloqueia: só vira
            else
                player:tryMove(dir, map)
                if player.moving then sendMove(dir) else player.dir = dir; sendDir(dir) end
            end
        end
        player:update(dt, map, nil)
        camera:centerOn(player:pixelX(), player:pixelY(), map, w, h)
    elseif mode == "editor" and not mapprops.visible then
        local sp = 500 * dt; local dx, dy = 0, 0; local k = love.keyboard
        if k.isDown("a","left") then dx = dx - sp end
        if k.isDown("d","right") then dx = dx + sp end
        if k.isDown("w","up") then dy = dy - sp end
        if k.isDown("s","down") then dy = dy + sp end
        if dx ~= 0 or dy ~= 0 then camera:scroll(dx, dy, map, w, h) end
        editor:update(dt)
    end
    for _, rp in pairs(remotePlayers) do rp:update(dt, nil, nil) end
    for _, e in pairs(npcs) do e:update(dt, nil, nil) end
end

----------------------------------------------------------------------
local function bar(x, y, w, h, frac, r, g, bl, label, tr, tg, tb)
    love.graphics.setColor(0, 0, 0, 0.7)
    love.graphics.rectangle("fill", x - 1, y - 1, w + 2, h + 2)
    love.graphics.setColor(0.15, 0.15, 0.15)
    love.graphics.rectangle("fill", x, y, w, h)
    love.graphics.setColor(r, g, bl)
    love.graphics.rectangle("fill", x, y, w * math.max(0, math.min(1, frac)), h)
    love.graphics.setColor(tr or 1, tg or 1, tb or 1)
    love.graphics.print(label, x + 4, y + (h - 14) / 2)
end

local function drawHUD(w, h)
    local bx, bw, bh = 14, 200, 18
    local by = h - 102
    bar(bx, by, bw, bh, vit.hp / math.max(1, vit.maxHp), 0.8, 0.15, 0.15,
        ("HP %d/%d"):format(vit.hp, vit.maxHp))
    bar(bx, by + 24, bw, bh, vit.mp / math.max(1, vit.maxMp), 0.2, 0.4, 0.9,
        ("EA %d/%d"):format(vit.mp, vit.maxMp))
    bar(bx, by + 48, bw, bh, vit.ear / math.max(1, vit.maxEar), 0.92, 0.92, 0.98,
        ("EAR %d/%d"):format(vit.ear, vit.maxEar), 0, 0, 0)
    bar(bx, by + 72, bw, 10, vit.exp / math.max(1, vit.nextExp), 0.9, 0.8, 0.2, "")
    love.graphics.setColor(1, 1, 1)
    love.graphics.print(("Lv %d  EXP %d/%d"):format(vit.level, vit.exp, vit.nextExp), bx + bw + 8, by + 72 - 2)
    -- aura Mugen: aviso de desaceleração enquanto o servidor mantém o slow
    if player and player.slowPct and player.slowPct > 0 then
        local pulse = 0.5 + 0.5 * math.sin(love.timer.getTime() * 6)
        local msg = ("↓ Lentidão  -%d%%"):format(player.slowPct)
        love.graphics.setColor(0.1, 0.15, 0.28, 0.8)
        love.graphics.rectangle("fill", bx, by - 26, 150, 20, 4, 4)
        love.graphics.setColor(0.45, 0.7, 1, 0.6 + 0.4 * pulse)
        love.graphics.rectangle("line", bx, by - 26, 150, 20, 4, 4)
        love.graphics.setColor(0.7, 0.85, 1)
        love.graphics.print(msg, bx + 8, by - 24)
        love.graphics.setColor(1, 1, 1)
    end
    -- minimapa (ativável na janela de Opções, F10)
    if map and require("src.options").minimap then
        require("src.minimap"):draw(map, mapNum, player, remotePlayers, npcs)
    end
end

-- ficha NIP compacta no canto superior direito (rank/vila/elementos/PvP).
local function drawCharInfo(w, h)
    local ci = Nip.char
    local lines = {
        (player and player.name or "") .. "  [" .. Nip.rankName(ci.rank) .. "]",
        "Clã: " .. Nip.vilaName(ci.vila),
    }
    local els = Nip.elementList()
    if #els > 0 then lines[#lines + 1] = "Elem: " .. table.concat(els, ", ") end
    if (ci.org or 0) > 0 then lines[#lines + 1] = "Org: " .. Nip.orgName(ci.org) .. ((ci.orgAccess or 0) >= 1 and " (líder)" or "") end
    lines[#lines + 1] = ("PvP: %d/%d%s"):format(ci.pvpWins or 0, ci.pvpLosses or 0, ci.pk and "  PK" or "")
    if (ci.vipDays or 0) > 0 then lines[#lines + 1] = "VIP: " .. ci.vipDays .. "d" end
    if (ci.access or 0) >= 2 then lines[#lines + 1] = "[" .. Nip.accessName(ci.access) .. "]" end
    local font = love.graphics.getFont()
    local bw = 220
    for _, ln in ipairs(lines) do bw = math.max(bw, font:getWidth(ln) + 18) end
    bw = math.min(math.max(220, bw), math.max(220, w - 20))
    local lineH = 18
    local bh = #lines * lineH + 10
    local bx, by = w - bw - 10, 44
    love.graphics.setColor(0, 0, 0, 0.4)
    love.graphics.rectangle("fill", bx, by, bw, bh, 4, 4)
    for i, ln in ipairs(lines) do
        if i == 1 then love.graphics.setColor(ci.pk and 1 or 0.95, ci.pk and 0.5 or 0.85, ci.pk and 0.5 or 0.4)
        else love.graphics.setColor(0.8, 0.82, 0.9) end
        love.graphics.print(ln, bx + 8, by + 5 + (i - 1) * lineH)
    end
    love.graphics.setColor(1, 1, 1)
end

local GTILE = 32
-- desenha os recursos coletáveis (árvores/pedras) do mapa: usa o tile do tileset
-- definido na ResourceDef; troca p/ o gráfico "esgotado" quando a vida acaba.
-- desenha um tile do tileset na posição de tela (px,py)
local function blitTile(set, tx, ty, px, py)
    if not set or set <= 0 or not Tileset.exists(set) then return end
    local ts = Tileset.get(set); if not ts then return end
    Tileset.useKey(ts); Tileset.drawTile(ts, tx, ty, px, py); Tileset.clear()
end
-- percorre as células do stamp do recurso, chamando fn(cell, mapX, mapY)
local function forEachResCell(r, fn)
    local d = resourceDefs[r.defNum]; if not d then return end
    local st = r.exhausted and d.dead or d.alive
    if not st then return end
    for cy = 0, RES_GRID - 1 do
        for cx = 0, RES_GRID - 1 do
            local c = st[cy * RES_GRID + cx + 1]
            if c then fn(c, r.x - (d.originX or 0) + cx, r.y - (d.originY or 0) + cy) end
        end
    end
end
-- camada MÁSCARA (abaixo das entidades)
local function drawResourcesLower()
    for _, r in pairs(mapResources) do
        forEachResCell(r, function(c, mx, my)
            blitTile(c.maskSet, c.maskX, c.maskY, mx * GTILE, my * GTILE)
        end)
    end
end
-- camada FRINGE (acima das entidades: o jogador passa por trás)
local function drawResourcesUpper()
    for _, r in pairs(mapResources) do
        forEachResCell(r, function(c, mx, my)
            blitTile(c.fringeSet, c.fringeX, c.fringeY, mx * GTILE, my * GTILE)
        end)
    end
end

local function drawGroundItems()
    local t = love.timer.getTime()
    for _, it in pairs(groundItems) do
        local baseY = it.y * GTILE
        local bob = math.sin(t * 3 + it.x + it.y) * 2
        local px, py = it.x * GTILE, baseY + bob
        love.graphics.setColor(0, 0, 0, 0.3)
        love.graphics.ellipse("fill", px + GTILE / 2, baseY + GTILE - 4, 11, 4)
        love.graphics.setColor(1, 1, 1)
        if not ItemGfx.draw(it.num, px, py, 1) then
            love.graphics.setColor(0.85, 0.7, 0.2)
            love.graphics.rectangle("fill", px + 9, py + 9, 14, 14)
            love.graphics.setColor(1, 1, 1)
        end
    end
end

-- efeito procedural de spell: anel expansivo colorido por tipo no ponto de impacto
-- desenha os efeitos de spell de UMA camada: layer 1 = abaixo do player,
-- layer 2 = acima. Animações usam as camadas reais; o fallback (anel) só na de cima.
local function drawSpellFx(layer)
    for _, fx in ipairs(spellFx) do
        local cx, cy
        if fx.attach then -- segue a entidade (ex.: tick de domínio sobre o oponente)
            local e = casterEntity(fx.attach)
            if e then cx, cy = e:pixelX(), e:pixelY()
            else cx, cy = fx.x * GTILE + GTILE / 2, fx.y * GTILE + GTILE / 2 end
        else
            cx, cy = fx.x * GTILE + GTILE / 2, fx.y * GTILE + GTILE / 2
        end
        if fx.anim and fx.anim > 0 and Anim.exists(fx.anim) then
            Anim.drawLayerNum(fx.anim, layer, cx, cy, fx.t, 1)
        elseif layer == 2 then -- anel procedural (sem animação definida)
            local prog = fx.t / (fx.dur or 0.5)
            local r = 6 + prog * 26
            local a = 1 - prog
            local cr, cg, cb = 1, 0.5, 0.15
            if fx.typ == 2 then cr, cg, cb = 0.3, 1, 0.4
            elseif fx.typ == 3 or fx.typ == 1 then cr, cg, cb = 0.3, 0.6, 1 end
            love.graphics.setColor(cr, cg, cb, a)
            love.graphics.setLineWidth(3)
            love.graphics.circle("line", cx, cy, r)
            love.graphics.setColor(cr, cg, cb, a * 0.4)
            love.graphics.circle("fill", cx, cy, r * 0.6)
            love.graphics.setLineWidth(1)
        end
    end
    love.graphics.setColor(1, 1, 1)
end

-- desenha os projéteis em voo, interpolando a posição entre o tile de origem e
-- o alcance pela velocidade recebida no spawn (acima das entidades).
local function drawProjectiles()
    for _, pr in pairs(projectiles) do
        local traveled = pr.t / (pr.speed > 0 and pr.speed or 0.09)
        if traveled > pr.range then traveled = pr.range end
        local dx, dy = 0, 0
        if pr.dir == 0 then dy = -1
        elseif pr.dir == 1 then dy = 1
        elseif pr.dir == 2 then dx = -1
        elseif pr.dir == 3 then dx = 1 end
        local cx = (pr.x + dx * traveled) * GTILE + GTILE / 2
        local cy = (pr.y + dy * traveled) * GTILE + GTILE / 2
        if pr.anim and pr.anim > 0 and Anim.exists(pr.anim) then
            Anim.drawLayerNum(pr.anim, 2, cx, cy, pr.t, 1)
        else -- fallback procedural: uma faísca viajando
            love.graphics.setColor(1, 0.85, 0.3, 1)
            love.graphics.circle("fill", cx, cy, 5)
            love.graphics.setColor(1, 0.6, 0.15, 0.5)
            love.graphics.circle("fill", cx, cy, 8)
            love.graphics.setColor(1, 1, 1)
        end
    end
end

-- desenha as animações de permanência dos domínios ativos, presas ao dono
-- (abaixo das entidades: "atrás do personagem" ou "área em volta").
-- onTop=true desenha só os de "área" (por cima das entidades); false só os
-- "atrás" (abaixo das entidades).
local function drawDomains(onTop)
    for idx, dom in pairs(domains) do
        if (dom.place ~= 0) == onTop then -- "área" = por cima; "atrás" = abaixo
            -- centro: fixa onde começou, ou segue o dono
            local cx, cy
            if dom.fixed then
                cx = dom.ax * GTILE + GTILE / 2 + (dom.offX or 0)
                cy = dom.ay * GTILE + GTILE / 2 + (dom.offY or 0)
            else
                local e = casterEntity(idx)
                if e then cx = e:pixelX() + (dom.offX or 0); cy = e:pixelY() + (dom.offY or 0) end
            end
            if cx then
                -- place 2 = "saindo dele": eleva a anim p/ cima da cabeça do dono
                if dom.place == 2 then cy = cy - GTILE end
                -- quando a anim de permanência termina e ainda há tempo, assume o
                -- "final frame" (anim final) pelo resto da duração.
                local anim, t = dom.anim, dom.t
                if dom.finalAnim and dom.finalAnim > 0 and dom.mainDur and dom.mainDur > 0
                    and dom.t >= dom.mainDur then
                    anim, t = dom.finalAnim, dom.t - dom.mainDur
                end
                if anim and anim > 0 and Anim.exists(anim) then
                    Anim.draw(anim, cx, cy, t, dom.scale or 1)
                end
            end
        end
    end
end

function DrawPersistentSpellAnims(onTop)
    for _, fx in pairs(PersistAnims) do
        if (fx.place ~= 0) == onTop then
            local cx, cy
            if fx.fixed then
                cx = fx.ax * GTILE + GTILE / 2 + (fx.offX or 0)
                cy = fx.ay * GTILE + GTILE / 2 + (fx.offY or 0)
            else
                local e = casterEntity(fx.owner)
                if e then cx = e:pixelX() + (fx.offX or 0); cy = e:pixelY() + (fx.offY or 0) end
            end
            if cx then
                -- place 2 = "saindo dele": eleva a anim p/ cima da cabeça do dono
                if fx.place == 2 then cy = cy - GTILE end
                local anim, t = fx.anim, fx.t
                if fx.finalAnim and fx.finalAnim > 0 and fx.mainDur and fx.mainDur > 0
                    and fx.t >= fx.mainDur then
                    anim, t = fx.finalAnim, fx.t - fx.mainDur
                end
                if anim and anim > 0 and Anim.exists(anim) then
                    Anim.draw(anim, cx, cy, t, fx.scale or 1)
                end
            end
        end
    end
end

-- marcador do alvo explícito (spells tipo Alvo): elipse sob os pés do alvo.
-- GLOBAL como DrawPersistentSpellAnims: as funções de draw que a chamam estão
-- no limite de 60 upvalues do LuaJIT (global não conta).
function DrawTargetMarker()
    local e
    if targetIdx > 0 then e = remotePlayers[targetIdx]
    elseif targetIdx < 0 then e = npcs[-targetIdx] end
    if not e then return end
    love.graphics.setColor(1, 0.3, 0.2, 0.9)
    love.graphics.setLineWidth(2)
    love.graphics.ellipse("line", e:pixelX(), e:pixelY() + GTILE / 2 - 3, GTILE * 0.45, GTILE * 0.2)
    love.graphics.setLineWidth(1)
    love.graphics.setColor(1, 1, 1)
end

-- balões de fala (say) sobre o personagem
local function drawBubbles()
    local fnt = love.graphics.getFont()
    for idx, bub in pairs(bubbles) do
        local e = casterEntity(idx)
        if e and bub.text and bub.text ~= "" then
            local tw = fnt:getWidth(bub.text)
            local th = fnt:getHeight()
            local cx = e:pixelX()
            local by = e:pixelY() - 56 -- acima da cabeça
            local pad = 6
            local bw, bh = tw + pad * 2, th + pad
            local bx = cx - bw / 2
            love.graphics.setColor(0, 0, 0, 0.78)
            love.graphics.rectangle("fill", bx, by - bh, bw, bh, 5, 5)
            -- "rabicho" do balão apontando pro personagem
            love.graphics.polygon("fill", cx - 5, by, cx + 5, by, cx, by + 6)
            love.graphics.setColor(1, 1, 1, 1)
            love.graphics.print(bub.text, bx + pad, by - bh + pad / 2)
        end
    end
    love.graphics.setColor(1, 1, 1, 1)
end

local function drawEntities()
    local list = { player }
    for _, rp in pairs(remotePlayers) do list[#list+1] = rp end
    for _, e in pairs(npcs) do list[#list+1] = e end
    table.sort(list, function(a, b) return a:depth() < b:depth() end)
    for _, e in ipairs(list) do e:draw() end
end

function love.draw()
    if screen == "menu" then menu:draw(); return end
    if mode == "npc" then npcEditor:draw(); return end
    if mode == "item" then itemEditor:draw(); return end
    if mode == "spell" then spellEditor:draw(); return end
    if mode == "anim" then animEditor:draw(); return end
    if mode == "shop" then shopEditor:draw(); return end
    if mode == "sprite" then spriteEditor:draw(); return end
    if mode == "quest" then questEditor:draw(); return end
    if mode == "class" then classEditor:draw(); return end
    if mode == "clan" then require("src.clandb").editor:draw(); return end
    if mode == "dojutsu" then dojutsuEditor:draw(); return end
    if mode == "passive" then special.passiveEditor:draw(); return end
    if mode == "weather" then special.weatherEditor:draw(); return end
    if mode == "aihelp" then special.aiHelp:draw(); return end
    if mode == "resource" then resourceEditor:draw(); return end
    if mode == "craftedit" then craftEditor:draw(); return end
    if not map then love.graphics.print("Conectando...", 20, 20); return end
    local w, h = love.graphics.getDimensions()
    love.graphics.clear(0.04, 0.04, 0.06)

    local slices = mode ~= "editor" and Render.clashSlices() or nil
    if slices then
        -- COLISÃO DE DOMÍNIOS: o mundo é UM SÓ (entidades desenhadas UMA vez,
        -- movimento livre entre as fatias). Cada fatia só troca o CENÁRIO pela
        -- arena do seu domínio (alinhada às coordenadas do mundo) e mostra a
        -- anim de permanência daquele domínio, centralizada na fatia.
        local Anim2 = require("src.anim") -- require inline (limite de upvalues)
        local n = #slices
        -- 1) cenário por fatia: tiles/fundo da arena com a MESMA câmera do mundo
        for i, sl in ipairs(slices) do
            local sx = math.floor((i - 1) * w / n)
            local sw = math.ceil(w / n)
            love.graphics.setScissor(sx, 0, sw, h)
            camera:apply()
            local am = Render.previewMap(sl.mapNum) or map
            Render.drawBackground(am)
            local aMinX, aMinY, aMaxX, aMaxY = Render.visibleBounds(camera, am, w, h)
            Render.drawLower(am, aMinX, aMinY, aMaxX, aMaxY)
            camera:reset()
            love.graphics.setScissor()
        end
        -- 2) mundo único: entidades/efeitos uma vez, tela cheia (sem duplicar)
        camera:apply()
        drawGroundItems()
        drawSpellFx(1)
        DrawPersistentSpellAnims(false)
        DrawTargetMarker()
        drawEntities()
        DrawPersistentSpellAnims(true)
        drawSpellFx(2)
        drawProjectiles()
        camera:reset()
        -- 3) camadas de cima da arena + anim do domínio de cada fatia
        for i, sl in ipairs(slices) do
            local sx = math.floor((i - 1) * w / n)
            local sw = math.ceil(w / n)
            love.graphics.setScissor(sx, 0, sw, h)
            camera:apply()
            local am = Render.previewMap(sl.mapNum) or map
            local aMinX, aMinY, aMaxX, aMaxY = Render.visibleBounds(camera, am, w, h)
            Render.drawUpper(am, aMinX, aMinY, aMaxX, aMaxY)
            camera:reset()
            local dom = domains[sl.idx]
            if dom then
                local anim, t = dom.anim, dom.t
                if dom.finalAnim and dom.finalAnim > 0 and dom.mainDur and dom.mainDur > 0
                    and dom.t >= dom.mainDur then
                    anim, t = dom.finalAnim, dom.t - dom.mainDur
                end
                if anim and anim > 0 and Anim2.exists(anim) then
                    Anim2.draw(anim, sx + sw / 2, h / 2, t, dom.scale or 1)
                end
            end
            require("src.weather").drawArea(am.weather or 0, "clash:" .. tostring(sl.idx) .. ":" .. tostring(sl.mapNum), sx, 0, sw, h)
            love.graphics.setScissor()
        end
        -- textos flutuantes/balões por cima de tudo, na câmera do mundo
        camera:apply()
        Floaters.draw()
        drawBubbles()
        camera:reset()
    else
        camera:apply()
        Render.drawBackground(map) -- PNG de fundo do mapa, atrás de todos os tiles
        local minX, minY, maxX, maxY = Render.visibleBounds(camera, map, w, h)
        Render.drawLower(map, minX, minY, maxX, maxY)
        drawResourcesLower() -- camada máscara dos recursos (chão), abaixo das entidades
        drawGroundItems()
        drawSpellFx(1) -- camada 0: abaixo das entidades
        drawDomains(false) -- domínio "atrás": abaixo das entidades
        DrawPersistentSpellAnims(false)
        DrawTargetMarker() -- alvo explícito: marca sob os pés, abaixo da entidade
        drawEntities()
        drawResourcesUpper() -- camada fringe dos recursos: o jogador passa por trás
        drawDomains(true)  -- domínio "área": POR CIMA das entidades
        DrawPersistentSpellAnims(true)
        drawSpellFx(2) -- camada 1: acima das entidades
        drawProjectiles() -- projéteis em voo (SpellTypeReta)
        Render.drawUpper(map, minX, minY, maxX, maxY)
        Render.drawMapAnimations(map, minX, minY, maxX, maxY)
        Floaters.draw()
        drawBubbles() -- balões de fala (say) por cima de tudo no mundo
        if mode == "editor" then editor:drawWorld() end
        camera:reset()
    end
    if not slices then require("src.weather").draw() end
    Render.drawDomainClash(w, h) -- moldura da colisão: tinta leve + nomes + divisores
    Render.drawDomainDuel(w) -- barra do embate de domínios (empate: consumo de EA)

    if mode == "editor" then
        editor:drawUI()
        if mapprops.visible then mapprops:draw() end
    elseif mode == "menu" then
        love.graphics.setColor(0,0,0,0.55); love.graphics.rectangle("fill", 0, 0, w, 24)
        love.graphics.setColor(1,1,1); love.graphics.print(status, 8, 5)
        adminmenu:draw()
    else
        local n = 1; for _ in pairs(remotePlayers) do n = n + 1 end
        love.graphics.setColor(0,0,0,0.55); love.graphics.rectangle("fill", 0, 0, w, 24)
        love.graphics.setColor(1,1,1)
        love.graphics.print(("%s  |  %s  |  %d on  |  ESPAÇO=atacar 1-0=técnica H=técnicas I=personagem F=falar C=craft G=amigos J=quests F10=opções%s")
            :format(connState=="online" and "ONLINE" or "OFFLINE", status, n,
                require("src.build").GAME and "" or " INSERT=editores"), 8, 5)
        drawHUD(w, h)
        Floaters.drawScreen() -- anúncios grandes (Level Up, missão concluída) no centro
        if isStunned() then -- aviso central de atordoamento
            local msg = ("ATORDOADO!  %.1fs"):format(stunUntil - love.timer.getTime())
            local fnt = love.graphics.getFont()
            local tw = fnt:getWidth(msg)
            local bx = (w - tw) / 2 - 12
            love.graphics.setColor(0, 0, 0, 0.6); love.graphics.rectangle("fill", bx, 70, tw + 24, 26)
            love.graphics.setColor(1, 0.9, 0.3); love.graphics.print(msg, bx + 12, 74)
            love.graphics.setColor(1, 1, 1)
        end
        if CastBar then -- barra de cast acima da hotbar (enche na duração)
            local cw, chh = 240, 16
            local bx, by = (w - cw) / 2, h - 96
            local frac = math.min(1, CastBar.t / math.max(0.01, CastBar.dur))
            love.graphics.setColor(0, 0, 0, 0.75)
            love.graphics.rectangle("fill", bx - 2, by - 2, cw + 4, chh + 4, 4, 4)
            love.graphics.setColor(0.15, 0.15, 0.22)
            love.graphics.rectangle("fill", bx, by, cw, chh, 3, 3)
            love.graphics.setColor(0.35, 0.75, 1)
            love.graphics.rectangle("fill", bx, by, cw * frac, chh, 3, 3)
            love.graphics.setColor(1, 1, 1)
            love.graphics.printf(CastBar.name or "", bx, by + 1, cw, "center")
        end
        hotbar:draw()
        equipment:draw(drag)
        inventory:draw(drag)
        shop:draw()
        bank:draw()
        trade:draw()
        party:draw()
        drawCharInfo(w, h)
        tops:draw()
        questLog:draw()
        special:draw()
        craft:draw()
        friends:draw()
        questOffer:draw()
        special.skillTree:draw(drag)
        if special.playerPanel then special.playerPanel:draw(drag) end
        chat:draw()
        if targetIdx > 0 and remotePlayers[targetIdx] then
            love.graphics.setColor(1, 1, 0.6)
            love.graphics.print("Alvo: " .. targetName .. "  (P=grupo  T=trocar)", 12, 26)
            love.graphics.setColor(1, 1, 1)
        elseif targetIdx < 0 and npcs[-targetIdx] then
            love.graphics.setColor(1, 1, 0.6)
            love.graphics.print("Alvo: " .. targetName, 12, 26)
            love.graphics.setColor(1, 1, 1)
        end
        if drag then
            local mx, my = love.mouse.getPosition()
            love.graphics.setColor(1, 1, 1)
            if drag.src == "spell" then
                if not require("src.spellgfx").draw(drag.icon or 0, mx - 16, my - 16, 32) then
                    love.graphics.setColor(0.42, 0.33, 0.62)
                    love.graphics.rectangle("fill", mx - 13, my - 13, 26, 26, 4, 4)
                    love.graphics.setColor(1, 1, 1)
                end
            elseif not ItemGfx.draw(drag.num, mx - 16, my - 16, 1) then
                love.graphics.setColor(0.85, 0.7, 0.2)
                love.graphics.rectangle("fill", mx - 12, my - 12, 24, 24)
                love.graphics.setColor(1, 1, 1)
            end
        end
    end

    if toastT > 0 then
        love.graphics.setColor(0,0,0,0.7)
        local tw = font:getWidth(toast) + 24
        love.graphics.rectangle("fill", (w-tw)/2, h-70, tw, 30, 4, 4)
        love.graphics.setColor(1,1,0.6); love.graphics.print(toast, (w-tw)/2 + 12, h-63)
        love.graphics.setColor(1,1,1)
    end
    require("src.options").draw() -- janela de opções (F10) por cima do HUD
    Picker.draw() -- seletor de item/etc. por cima de tudo (editores)
end

----------------------------------------------------------------------
-- HUDs de inventário/equipamento: clique inicia drag; dir. larga/desequipa;
-- clique nos stats aloca ponto. Retorna true se consumiu o clique.
local function handleHudPress(x, y, btn)
    if mode ~= "game" then return false end
    if special.playerPanel and special.playerPanel.visible then
        local d, used = special.playerPanel:mousepressed(x, y, btn)
        if d then drag = d end
        if used then return true end
    end
    local sd, used = special.skillTree:mousepressed(x, y, btn)
    if sd then drag = sd end
    if used then return true end
    if hotbar:mousepressed(x, y, btn) then return true end
    -- banco (tem prioridade sobre inv/eq quando aberto): clique deposita/retira
    if bank.visible then return bank:mousepressed(x, y, btn) end
    if btn == 1 then
        local i = inventory:hitSlot(x, y)
        if i then
            local s = inventory:itemAt(i)
            if s then drag = { src = "inv", slot = i, num = s.num } end
            return true
        end
        local e = equipment:hitSlot(x, y)
        if e then
            local n = equipment:itemAt(e)
            if n then drag = { src = "eq", slot = e, num = n } end
            return true
        end
        local st = equipment:statAt(x, y)
        if st then sendUseStatPoint(st - 1); return true end
        if inventory:inside(x, y) or equipment:inside(x, y) then return true end
    elseif btn == 2 then
        local i = inventory:hitSlot(x, y)
        if i then
            if inventory:itemAt(i) then sendDropItem(i - 1) end
            return true
        end
        local e = equipment:hitSlot(x, y)
        if e then
            if equipment:itemAt(e) then sendUnequip(e - 1) end
            return true
        end
        if inventory:inside(x, y) or equipment:inside(x, y) then return true end
    end
    return false
end

-- soltar o item arrastado: define o destino (mover, equipar, desequipar, depositar/retirar).
local function handleHudRelease(x, y, btn)
    if mode ~= "game" or btn ~= 1 then return false end
    if not drag then return false end
    if special.playerPanel and special.playerPanel.visible and special.playerPanel:mousereleased(x, y, btn, drag) then
        drag = nil
        return true
    end
    local d = drag; drag = nil
    local ti = inventory:hitSlot(x, y)
    local te = equipment:hitSlot(x, y)
    local th = hotbar:slotAt(x, y) -- soltou sobre o hotbar?
    if d.src == "inv" then
        if th then hotbar:assignItem(th, d.num)                          -- inv -> hotbar = atalho de item
        elseif te then sendEquip(d.slot - 1)                             -- inv -> equip = equipar
        elseif ti and ti ~= d.slot then sendMoveInv(d.slot - 1, ti - 1)  -- mover/trocar de slot
        elseif ti == d.slot then sendUseItem(d.slot - 1) end             -- soltou no mesmo = usar
    elseif d.src == "eq" then
        if ti then sendUnequip(d.slot - 1) end                            -- equip -> inv = desequipar
    elseif d.src == "spell" then
        if th then hotbar:assignSpell(th, d.num) end                       -- spell -> hotbar = atalho de técnica inata
    end
    return true
end

function love.mousepressed(x, y, btn)
    if Picker.mousepressed(x, y, btn) then return end -- seletor tem prioridade
    if require("src.options").mousepressed(x, y, btn) then return end -- opções (F10)
    if screen == "menu" then menu:mousepressed(x, y, btn); return end
    if mode == "game" and tops.visible then tops:mousepressed(x, y, btn); return end
    if mode == "game" and questOffer:visible() then questOffer:mousepressed(x, y, btn); return end
    if mode == "game" and questLog.visible then questLog:mousepressed(x, y, btn); return end
    if mode == "game" and special.visible then special:mousepressed(x, y, btn); return end
    if mode == "game" and craft.visible and craft:mousepressed(x, y, btn) then return end
    if mode == "game" and friends.visible and friends:mousepressed(x, y, btn) then return end
    if mode == "game" and shop.visible then shop:mousepressed(x, y, btn); return end
    if mode == "game" and trade.visible then trade:mousepressed(x, y, btn); return end
    if handleHudPress(x, y, btn) then return end
    if mode == "npc" then npcEditor:mousepressed(x, y, btn); return end
    if mode == "item" then itemEditor:mousepressed(x, y, btn); return end
    if mode == "spell" then spellEditor:mousepressed(x, y, btn); return end
    if mode == "anim" then animEditor:mousepressed(x, y, btn); return end
    if mode == "shop" then shopEditor:mousepressed(x, y, btn); return end
    if mode == "sprite" then spriteEditor:mousepressed(x, y, btn); return end
    if mode == "quest" then questEditor:mousepressed(x, y, btn); return end
    if mode == "class" then classEditor:mousepressed(x, y, btn); return end
    if mode == "clan" then require("src.clandb").editor:mousepressed(x, y, btn); return end
    if mode == "dojutsu" then dojutsuEditor:mousepressed(x, y, btn); return end
    if mode == "passive" then special.passiveEditor:mousepressed(x, y, btn); return end
    if mode == "weather" then special.weatherEditor:mousepressed(x, y, btn); return end
    if mode == "aihelp" then special.aiHelp:mousepressed(x, y, btn); return end
    if mode == "resource" then resourceEditor:mousepressed(x, y, btn); return end
    if mode == "craftedit" then craftEditor:mousepressed(x, y, btn); return end
    if mode == "editor" and mapprops.visible then mapprops:mousepressed(x, y, btn); return end
    if mode == "menu" then adminmenu:mousepressed(x, y, btn); return
    elseif mode == "editor" then editor:mousepressed(x, y, btn); return end
    -- jogo: clicar num jogador/NPC o seleciona como alvo (grupo/troca e spells
    -- tipo Alvo); clicar no chão desmarca. O servidor acompanha via C_TARGET.
    if mode == "game" and btn == 1 and map then
        local tx, ty = camera:mouseTile(x, y)
        local prev = targetIdx
        targetIdx, targetName = 0, ""
        for idx, rp in pairs(remotePlayers) do
            if rp.x == tx and rp.y == ty then targetIdx, targetName = idx, rp.name; break end
        end
        if targetIdx == 0 then -- sem player no tile: tenta NPC (alvo = -slot)
            for slot, e in pairs(npcs) do
                if e.x == tx and e.y == ty then targetIdx, targetName = -slot, e.name or "NPC"; break end
            end
        end
        if targetIdx ~= prev then SendTarget(targetIdx) end
    end
end
function love.mousereleased(x, y, btn)
    if handleHudRelease(x, y, btn) then return end
    if mode == "quest" then questEditor:mousereleased(x, y, btn); return end
    if mode == "class" then classEditor:mousereleased(x, y, btn); return end
    if mode == "clan" then require("src.clandb").editor:mousereleased(x, y, btn); return end
    if mode == "dojutsu" then dojutsuEditor:mousereleased(x, y, btn); return end
    if mode == "passive" then special.passiveEditor:mousereleased(x, y, btn); return end
    if mode == "weather" then special.weatherEditor:mousereleased(x, y, btn); return end
    if mode == "aihelp" then special.aiHelp:mousereleased(x, y, btn); return end
    if mode == "sprite" then spriteEditor:mousereleased(x, y, btn); return end
    if mode == "spell" then spellEditor:mousereleased(x, y, btn); return end
    if mode == "anim" then animEditor:mousereleased(x, y, btn); return end
    if mode == "resource" then resourceEditor:mousereleased(x, y, btn); return end
    if mode == "editor" and mapprops.visible then mapprops:mousereleased(x, y, btn); return end
    if screen == "play" and mode == "editor" then editor:mousereleased(x, y, btn) end
end
function love.mousemoved(x, y, dx, dy)
    if mode == "quest" then questEditor:mousemoved(x, y, dx, dy); return end
    if mode == "class" then classEditor:mousemoved(x, y, dx, dy); return end
    if mode == "clan" then require("src.clandb").editor:mousemoved(x, y, dx, dy); return end
    if mode == "dojutsu" then dojutsuEditor:mousemoved(x, y, dx, dy); return end
    if mode == "passive" then special.passiveEditor:mousemoved(x, y, dx, dy); return end
    if mode == "weather" then special.weatherEditor:mousemoved(x, y, dx, dy); return end
    if mode == "aihelp" then special.aiHelp:mousemoved(x, y, dx, dy); return end
    if mode == "sprite" then spriteEditor:mousemoved(x, y, dx, dy); return end
    if mode == "spell" then spellEditor:mousemoved(x, y, dx, dy); return end
    if mode == "anim" then animEditor:mousemoved(x, y, dx, dy); return end
    if mode == "resource" then resourceEditor:mousemoved(x, y, dx, dy); return end
    if mode == "editor" and mapprops.visible then mapprops:mousemoved(x, y); return end
    if screen == "play" and mode == "editor" then editor:mousemoved(x, y, dx, dy) end
end
function love.resize(w, h)
    -- recoloca os elementos ancorados na borda (editor de mapa) e ajusta a câmera
    if editor and editor.buildUI then editor:buildUI() end
    if special and special.aiHelp then special.aiHelp:resize() end
    if camera and map then
        if mode == "editor" then camera:clamp(map, w, h)
        elseif player and player.pixelX then camera:centerOn(player:pixelX(), player:pixelY(), map, w, h) end
    end
end
function love.wheelmoved(dx, dy)
    if Picker.wheelmoved(dy) then return end
    if screen == "play" and mode == "game" and special.playerPanel and special.playerPanel:wheelmoved(dx, dy) then return end
    if screen == "play" and mode == "game" and special.skillTree:wheelmoved(dx, dy) then return end
    if screen == "play" and mode == "npc" then npcEditor:wheelmoved(dx, dy); return end
    if screen == "play" and mode == "item" then itemEditor:wheelmoved(dx, dy); return end
    if screen == "play" and mode == "spell" then spellEditor:wheelmoved(dx, dy); return end
    if screen == "play" and mode == "anim" then animEditor:wheelmoved(dx, dy); return end
    if screen == "play" and mode == "shop" then shopEditor:wheelmoved(dx, dy); return end
    if screen == "play" and mode == "sprite" then spriteEditor:wheelmoved(dx, dy); return end
    if screen == "play" and mode == "quest" then questEditor:wheelmoved(dx, dy); return end
    if screen == "play" and mode == "class" then classEditor:wheelmoved(dx, dy); return end
    if screen == "play" and mode == "clan" then require("src.clandb").editor:wheelmoved(dx, dy); return end
    if screen == "play" and mode == "dojutsu" then dojutsuEditor:wheelmoved(dx, dy); return end
    if screen == "play" and mode == "passive" then special.passiveEditor:wheelmoved(dx, dy); return end
    if screen == "play" and mode == "weather" then special.weatherEditor:wheelmoved(dx, dy); return end
    if screen == "play" and mode == "aihelp" then special.aiHelp:wheelmoved(dx, dy); return end
    if screen == "play" and mode == "resource" then resourceEditor:wheelmoved(dx, dy); return end
    if screen == "play" and mode == "editor" and not mapprops.visible then editor:wheelmoved(dx, dy) end
end
function love.textinput(t)
    if Picker.textinput(t) then return end
    if mode == "game" and chat.active then chat:textinput(t); return end
    if mode == "game" and friends.visible then friends:textinput(t); return end
    if screen == "menu" then menu:textinput(t)
    elseif mode == "menu" then adminmenu:textinput(t)
    elseif mode == "npc" then npcEditor:textinput(t)
    elseif mode == "item" then itemEditor:textinput(t)
    elseif mode == "spell" then spellEditor:textinput(t)
    elseif mode == "anim" then animEditor:textinput(t)
    elseif mode == "shop" then shopEditor:textinput(t)
    elseif mode == "sprite" then spriteEditor:textinput(t)
    elseif mode == "quest" then questEditor:textinput(t)
    elseif mode == "class" then classEditor:textinput(t)
    elseif mode == "clan" then require("src.clandb").editor:textinput(t)
    elseif mode == "resource" then resourceEditor:textinput(t)
    elseif mode == "craftedit" then craftEditor:textinput(t)
    elseif mode == "dojutsu" then dojutsuEditor:textinput(t)
    elseif mode == "passive" then special.passiveEditor:textinput(t)
    elseif mode == "weather" then special.weatherEditor:textinput(t)
    elseif mode == "aihelp" then special.aiHelp:textinput(t)
    elseif mode == "editor" and mapprops.visible then mapprops:textinput(t)
    elseif mode == "editor" then editor:textinput(t) end
end

function love.keypressed(key, _, isrepeat)
    -- F11: alterna tela cheia (em qualquer tela/modo) e persiste nas opções
    if key == "f11" then
        local fs = not love.window.getFullscreen()
        love.window.setFullscreen(fs, "desktop")
        require("src.options").syncFullscreen(fs)
        return
    end
    if Picker.keypressed(key) then return end -- seletor aberto captura o teclado
    if screen == "menu" then
        if key == "escape" then love.event.quit() end
        menu:keypressed(key); return
    end
    if mode == "editor" and mapprops.visible then mapprops:keypressed(key); return end
    if mode == "npc" then
        if key == "insert" or key == "escape" then mode = "game"; return end
        npcEditor:keypressed(key); return
    end
    if mode == "item" then
        if key == "insert" or key == "escape" then mode = "game"; return end
        itemEditor:keypressed(key); return
    end
    if mode == "spell" then
        if key == "insert" or key == "escape" then mode = "game"; return end
        spellEditor:keypressed(key); return
    end
    if mode == "anim" then
        if key == "insert" or key == "escape" then mode = "game"; return end
        animEditor:keypressed(key); return
    end
    if mode == "shop" then
        if key == "insert" or key == "escape" then mode = "game"; return end
        shopEditor:keypressed(key); return
    end
    if mode == "sprite" then
        if key == "insert" or key == "escape" then mode = "game"; return end
        spriteEditor:keypressed(key); return
    end
    if mode == "quest" then
        if key == "insert" or key == "escape" then mode = "game"; return end
        questEditor:keypressed(key); return
    end
    if mode == "class" then
        if key == "insert" or key == "escape" then mode = "game"; return end
        classEditor:keypressed(key); return
    end
    if mode == "clan" then
        if key == "insert" or key == "escape" then mode = "game"; return end
        require("src.clandb").editor:keypressed(key); return
    end
    if mode == "resource" then
        if key == "insert" or key == "escape" then mode = "game"; return end
        resourceEditor:keypressed(key); return
    end
    if mode == "craftedit" then
        if key == "insert" or key == "escape" then mode = "game"; return end
        craftEditor:keypressed(key); return
    end
    if mode == "dojutsu" then
        if key == "insert" or key == "escape" then mode = "game"; return end
        dojutsuEditor:keypressed(key); return
    end
    if mode == "passive" then
        if key == "insert" or key == "escape" then mode = "game"; return end
        special.passiveEditor:keypressed(key); return
    end
    if mode == "weather" then
        if key == "insert" or key == "escape" then mode = "game"; return end
        special.weatherEditor:keypressed(key); return
    end
    if mode == "aihelp" then
        if key == "insert" or key == "escape" then mode = "game"; return end
        special.aiHelp:keypressed(key); return
    end
    -- admin menu: campo de mapa captura return/backspace (INSERT/ESC caem fora p/ fechar)
    if mode == "menu" and adminmenu:keypressed(key) then return end
    -- chat aberto captura o teclado (em jogo)
    if mode == "game" and chat.active then
        if key == "return" or key == "kpenter" then chat:submit()
        elseif key == "escape" then chat.active = false
        else chat:keypressed(key) end
        return
    end
    -- janela de amigos aberta: captura o teclado (digitar nome; G/ESC fecha)
    if mode == "game" and friends.visible then
        if key == "escape" or key == "g" then friends:close()
        else friends:keypressed(key) end
        return
    end
    -- oferta de missão: Y aceita, N/ESC recusa (tem prioridade sobre o resto)
    if mode == "game" and questOffer:visible() then
        if key == "y" then questOffer:accept()
        elseif key == "n" or key == "escape" then questOffer:close() end
        return
    end
    -- convite de grupo: Y/N
    if mode == "game" and party:keypressed(key) then return end
    -- janela de loja in-game: ESC fecha
    if mode == "game" and shop.visible and key == "escape" then shop:close(); return end
    if mode == "game" and bank.visible and key == "escape" then bank:close(); return end
    if mode == "game" and trade.visible and key == "escape" then sendTradeCancel(); return end
    if mode == "game" and tops.visible and key == "escape" then tops:close(); return end
    if mode == "game" and questLog.visible and key == "escape" then questLog:close(); return end
    if mode == "game" and special.playerPanel and special.playerPanel.visible and key == "escape" then special.playerPanel:close(); drag = nil; return end
    if mode == "game" and special.visible and key == "escape" then special:close(); return end
    if mode == "game" and craft.visible and key == "escape" then craft:toggle(); return end
    if mode == "game" and special.skillTree.visible and key == "escape" then special.skillTree:close(); drag = nil; return end
    if key == "insert" then
        if require("src.build").GAME then return end -- build de jogo: sem editores
        drag = nil
        if mode == "game" then mode = "menu"; adminmenu:onOpen()
        elseif mode == "menu" then mode = "game"
        elseif mode == "editor" then mode = "game" end
        return
    end
    if key == "escape" then
        if mode == "editor" then mode = "game"
        elseif mode == "menu" then mode = "game"
        else love.event.quit() end
        return
    end
    if mode == "game" and (key == "return" or key == "kpenter") then if not isrepeat then chat:open() end; return end
    if mode == "game" and key == "l" then if not isrepeat then sendPartyLeave() end; return end
    if mode == "game" and key == "p" then if not isrepeat and targetIdx > 0 then sendPartyInvite(targetIdx) end; return end
    if mode == "game" and key == "t" then
        if not isrepeat then
            if trade.req then sendTradeAccept(); trade.req = nil
            elseif targetIdx > 0 then sendTradeRequest(targetIdx) end
        end
        return
    end
    if mode == "game" and key == "f" then if not isrepeat then sendInteract() end; return end
    if mode == "game" and key == "i" then if not isrepeat and special.playerPanel then special.playerPanel:toggle(); drag = nil end; return end
    if mode == "game" and key == "h" then
        if not isrepeat and special.skillTree then
            special.skillTree:toggle()
            if special.skillTree.visible then api.requestSpells() end
            drag = nil
        end
        return
    end
    if mode == "game" and key == "e" then if not isrepeat and special.playerPanel then special.playerPanel:open(); drag = nil end; return end
    if mode == "game" and key == "b" then if not isrepeat and special.playerPanel then special.playerPanel:open(); drag = nil end; return end
    if mode == "game" and key == "o" then if not isrepeat then tops:toggle() end; return end
    if key == "f10" then if not isrepeat then require("src.options").toggle() end; return end
    if mode == "game" and key == "j" then if not isrepeat then questLog:toggle() end; return end
    -- (tecla K removida: o painel do personagem abre e fecha só com I)
    if mode == "game" and key == "g" then if not isrepeat then friends:toggle() end; return end
    if mode == "game" and key == "m" then
        if not isrepeat then
            setToast(Audio.toggleMute() and "Som mudo" or "Som ligado")
            require("src.options").persist()
        end
        return
    end
    if mode == "game" and key == "c" then
        if not isrepeat then craft:toggle(); if craft.visible then sendReqCrafts() end end
        return
    end
    if mode == "game" then
        local hi = Hotbar.keyIndex(key) -- 1-9,0,-,= acionam o hotbar (itens/técnicas)
        if hi then
            if not isrepeat then hotbar:trigger(hi) end
            return
        end
    end
    if mode == "game" and (key == "space" or key == "lctrl") then sendAttack(); return end
    if mode == "editor" then editor:keypressed(key) end
end
