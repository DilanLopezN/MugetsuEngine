-- Editor de Animação (fiel ao frmEditor_Animation do VB6): lista 1..255 +
-- Nome/Som + 2 camadas (0=abaixo do player, 1=acima), cada uma com Sprite,
-- Frame Count, Loop Count, Loop Time. Mostra a TIRA DE FRAMES com divisórias
-- (p/ acertar o recorte) e um PREVIEW animado ao vivo de cada camada e combinado.

local W = require("src.widgets")
local Skin = require("src.skin")
local Anim = require("src.anim")
local Picker = require("src.picker")

local MAX = 255
local LW = 230
local ROW = 22

local AnimEditor = {}
AnimEditor.__index = AnimEditor

-- (de)serialização — MESMA ordem do servidor (writeAnimationDef/readAnimationDef)
function AnimEditor.readDef(b)
    local d = { sprite = {}, frames = {}, loopCount = {}, loopTime = {}, holdFrame = {}, holdMs = {},
        offsetX = {}, offsetY = {}, spacing = {} }
    d.num = b:readInt32(); d.name = b:readString(); d.sound = b:readString(); d.scale = b:readInt32()
    for i = 1, 2 do
        d.sprite[i] = b:readInt32(); d.frames[i] = b:readInt32()
        d.loopCount[i] = b:readInt32(); d.loopTime[i] = b:readInt32()
        d.holdFrame[i] = b:readInt32(); d.holdMs[i] = b:readInt32()
        d.offsetX[i] = b:readInt32(); d.offsetY[i] = b:readInt32(); d.spacing[i] = b:readInt32()
    end
    local n = b:readInt32()
    if n and n > 0 then
        d.frameOff = {}
        for _ = 1, n do
            local layer, frame, dx, dy = b:readInt32(), b:readInt32(), b:readInt32(), b:readInt32()
            d.frameOff[Anim.frameKey(layer, frame)] = { dx = dx, dy = dy }
        end
    end
    return d
end

function AnimEditor.writeDef(b, d)
    b:writeInt32(d.num); b:writeString(d.name or ""); b:writeString(d.sound or ""); b:writeInt32(d.scale or 100)
    for i = 1, 2 do
        b:writeInt32((d.sprite and d.sprite[i]) or 0); b:writeInt32((d.frames and d.frames[i]) or 0)
        b:writeInt32((d.loopCount and d.loopCount[i]) or 0); b:writeInt32((d.loopTime and d.loopTime[i]) or 0)
        b:writeInt32((d.holdFrame and d.holdFrame[i]) or 0); b:writeInt32((d.holdMs and d.holdMs[i]) or 0)
        b:writeInt32((d.offsetX and d.offsetX[i]) or 0); b:writeInt32((d.offsetY and d.offsetY[i]) or 0)
        b:writeInt32((d.spacing and d.spacing[i]) or 0)
    end
    -- offsets por quadro (lista: layer,frame,dx,dy). Ignora os zerados.
    local list = {}
    for key, fo in pairs(d.frameOff or {}) do
        local dx, dy = math.floor((fo.dx or 0) + 0.5), math.floor((fo.dy or 0) + 0.5)
        if dx ~= 0 or dy ~= 0 then
            local L, F = key:match("^(%d+):(%d+)$")
            if L then list[#list + 1] = { tonumber(L), tonumber(F), dx, dy } end
        end
    end
    b:writeInt32(#list)
    for _, e in ipairs(list) do
        b:writeInt32(e[1]); b:writeInt32(e[2]); b:writeInt32(e[3]); b:writeInt32(e[4])
    end
end

function AnimEditor.new(api)
    local self = setmetatable({}, AnimEditor)
    self.api = api      -- { saveAnim = fn(def) }
    self.defs = {}
    self.selected = 1
    self.scroll = 0
    self.loaded = false
    self.dirty = false
    self.status = "Carregando catálogo..."
    return self
end

function AnimEditor:setDefs(list)
    self.defs = list
    self.loaded = true
    self:select(self.selected)
    self.status = "Catálogo carregado."
end

function AnimEditor:select(num)
    self.selected = math.max(1, math.min(MAX, num))
    self:buildUI()
end

-- campo numérico com botões  [-] [valor] [+]
function AnimEditor:numCtl(ui, x, y, label, value, minv, step)
    step = step or 1
    local f = ui:field(x + 24, y, 54, 22, label, value or 0, true)
    ui:button(x, y, 22, 22, "-", function() f.value = tostring(math.max(minv or 0, W.num(f, 0) - step)); self.dirty = true end)
    ui:button(x + 80, y, 22, 22, "+", function() f.value = tostring(W.num(f, 0) + step); self.dirty = true end)
    return f
end

function AnimEditor:buildUI()
    local d = self.defs[self.selected] or { num = self.selected, sprite = {}, frames = {}, loopCount = {}, loopTime = {} }
    self.dirty = false
    -- cópia dos offsets por quadro (edita separado até salvar)
    self.frameOff = {}
    if d.frameOff then for k, fo in pairs(d.frameOff) do self.frameOff[k] = { dx = fo.dx or 0, dy = fo.dy or 0 } end end
    self.dragMode = self.dragMode or "strip" -- "strip" = arrasta a tira; "frame" = 1 quadro
    self.selLayer, self.selFrame = self.selLayer or 1, self.selFrame or 0
    local ui = W.newManager(); self.ui = ui
    local x1 = LW + 30

    ui:button(x1 + 230, 8, 30, 24, "<<", function() self:select(self.selected - 1) end)
    ui:button(x1 + 264, 8, 30, 24, ">>", function() self:select(self.selected + 1) end)
    self.fName = ui:field(x1, 64, 280, 24, "Nome", d.name or "")
    self.fSound = ui:field(x1 + 300, 64, 150, 24, "Som (arquivo)", d.sound or "")
    ui:button(x1 + 454, 64, 34, 24, "♪", function()
        Picker.openSounds(function(name) self.fSound.value = name end)
    end, "Escolher um som da pasta assets/sound")
    self.cScale = self:numCtl(ui, x1 + 510, 64, "Escala %", d.scale or 100, 10, 10)
    -- modo de arraste da tira: tira inteira (offset) ou 1 quadro (reposicionar)
    self.bDragMode = ui:button(x1 + 640, 64, 200, 24,
        self.dragMode == "frame" and ("Arrastar: quadro (%d,%d)"):format(self.selLayer - 1, self.selFrame) or "Arrastar: tira inteira",
        function(bt)
            self.dragMode = (self.dragMode == "frame") and "strip" or "frame"
            bt.label = self.dragMode == "frame" and ("Arrastar: quadro (%d,%d)"):format(self.selLayer - 1, self.selFrame) or "Arrastar: tira inteira"
        end)

    -- controles por camada
    self.cSprite, self.cFrames, self.cLoops, self.cTime = {}, {}, {}, {}
    self.cHoldF, self.cHoldMs = {}, {}
    self.cOffX, self.cOffY, self.cSpacing = {}, {}, {}
    self.sheetBox = {} -- geometria da tira por camada (p/ arrastar)
    for layer = 1, 2 do
        local y = 142 + (layer - 1) * 250
        self.cSprite[layer] = self:numCtl(ui, x1, y, "Sprite", (d.sprite and d.sprite[layer]) or 0, 0)
        self.cFrames[layer] = self:numCtl(ui, x1 + 130, y, "Frames", (d.frames and d.frames[layer]) or 1, 1)
        self.cLoops[layer]  = self:numCtl(ui, x1 + 260, y, "Loops", (d.loopCount and d.loopCount[layer]) or 1, 0)
        self.cTime[layer]   = self:numCtl(ui, x1 + 390, y, "ms/frame", (d.loopTime and d.loopTime[layer]) or 80, 10, 10)
        -- travar num frame após X ms (0 = não trava). Frame 0-based.
        self.cHoldF[layer]  = self:numCtl(ui, x1 + 520, y, "Trava frame", (d.holdFrame and d.holdFrame[layer]) or 0, 0)
        self.cHoldMs[layer] = self:numCtl(ui, x1 + 660, y, "Trava após ms", (d.holdMs and d.holdMs[layer]) or 0, 0, 10)
        -- recorte fino dos frames (offset/espaço) — arraste a tira p/ ajustar
        self.cOffX[layer]   = self:numCtl(ui, x1 + 800, y, "OffX", (d.offsetX and d.offsetX[layer]) or 0, -99999)
        self.cOffY[layer]   = self:numCtl(ui, x1 + 920, y, "OffY", (d.offsetY and d.offsetY[layer]) or 0, -99999)
        self.cSpacing[layer]= self:numCtl(ui, x1 + 1040, y, "Espaço", (d.spacing and d.spacing[layer]) or 0, 0)
    end

    ui:button(x1, 656, 120, 30, "SALVAR", function() self:save() end)
    ui:button(x1 + 134, 656, 130, 30, "Limpar/Deletar", function() self:clearAnim() end)
end

function AnimEditor:gather()
    local function v(t, l) return W.num(t[l], 0) end
    return {
        num = self.selected, name = self.fName.value, sound = self.fSound.value, scale = W.num(self.cScale, 100),
        sprite = { v(self.cSprite, 1), v(self.cSprite, 2) },
        frames = { v(self.cFrames, 1), v(self.cFrames, 2) },
        loopCount = { v(self.cLoops, 1), v(self.cLoops, 2) },
        loopTime = { v(self.cTime, 1), v(self.cTime, 2) },
        holdFrame = { v(self.cHoldF, 1), v(self.cHoldF, 2) },
        holdMs = { v(self.cHoldMs, 1), v(self.cHoldMs, 2) },
        offsetX = { v(self.cOffX, 1), v(self.cOffX, 2) },
        offsetY = { v(self.cOffY, 1), v(self.cOffY, 2) },
        spacing = { v(self.cSpacing, 1), v(self.cSpacing, 2) },
        frameOff = self.frameOff,
    }
end

function AnimEditor:save()
    local d = self:gather()
    self.defs[self.selected] = d
    Anim.defs[self.selected] = d -- atualiza o catálogo global na hora
    self.api.saveAnim(d)
    self.dirty = false
    self.status = ("Animação %d (%s) salva!"):format(d.num, d.name)
end

function AnimEditor:clearAnim()
    local d = { num = self.selected, name = "", scale = 100, sprite = {}, frames = {}, loopCount = {}, loopTime = {} }
    self.defs[self.selected] = d
    Anim.defs[self.selected] = d
    self.api.saveAnim(d)
    self:buildUI()
    self.status = ("Animação %d limpa."):format(self.selected)
end

----------------------------------------------------------------------
function AnimEditor:inList(mx) return mx < LW end

function AnimEditor:mousepressed(mx, my, btn)
    if self:inList(mx) then
        if btn == 1 and my >= 40 then
            local idx = math.floor((my - 40 + self.scroll) / ROW) + 1
            if idx >= 1 and idx <= MAX then self:select(idx) end
        end
        return
    end
    -- arrastar a tira (offset) OU reposicionar 1 quadro, conforme o modo
    for layer = 1, 2 do
        local b = self.sheetBox and self.sheetBox[layer]
        if btn == 1 and b and mx >= b.x and mx < b.x + b.w and my >= b.y and my < b.y + b.h then
            if self.dragMode == "frame" then
                self.selLayer, self.selFrame = layer, self:frameAt(b, (mx - b.x) / (b.scale or 1))
                self:refreshDragLabel()
                self.dragLayer, self.dragFrame = layer, true
            else
                self.dragLayer, self.dragFrame = layer, false
            end
            return
        end
    end
    if self.ui then self.ui:mousepressed(mx, my, btn) end
end

-- índice (0-based) do quadro sob a posição relativa relx (em px do sprite)
function AnimEditor:frameAt(b, relx)
    local step = (b.fw or 1) + (b.spacing or 0)
    if step <= 0 then return 0 end
    local f = math.floor((relx - (b.offX or 0)) / step)
    return math.max(0, math.min((b.frames or 1) - 1, f))
end

function AnimEditor:refreshDragLabel()
    if self.bDragMode then
        self.bDragMode.label = self.dragMode == "frame"
            and ("Arrastar: quadro (%d,%d)"):format(self.selLayer - 1, self.selFrame)
            or "Arrastar: tira inteira"
    end
end

function AnimEditor:mousemoved(_, _, dmx, dmy)
    local layer = self.dragLayer
    if not (layer and self.sheetBox and self.sheetBox[layer]) then return end
    local sc = self.sheetBox[layer].scale or 1
    if sc <= 0 then return end
    if self.dragFrame then -- reposiciona o quadro selecionado
        local key = Anim.frameKey(self.selLayer, self.selFrame)
        local fo = self.frameOff[key]
        if not fo then fo = { dx = 0, dy = 0 }; self.frameOff[key] = fo end
        fo.dx = fo.dx + (dmx or 0) / sc
        fo.dy = fo.dy + (dmy or 0) / sc
        self.dirty = true
        return
    end
    local fx, fy = self.cOffX[layer], self.cOffY[layer]
    fx.value = tostring(math.floor(W.num(fx, 0) + (dmx or 0) / sc + 0.5))
    fy.value = tostring(math.floor(W.num(fy, 0) + (dmy or 0) / sc + 0.5))
    self.dirty = true
end

function AnimEditor:mousereleased(_, _, btn)
    if btn == 1 then self.dragLayer, self.dragFrame = nil, false end
end

function AnimEditor:wheelmoved(_, dy)
    local mx = love.mouse.getX()
    if self:inList(mx) then
        local _, h = love.graphics.getDimensions()
        local maxScroll = math.max(0, MAX * ROW - (h - 40))
        self.scroll = math.max(0, math.min(self.scroll - dy * ROW * 3, maxScroll))
    end
end

function AnimEditor:textinput(t) if self.ui then self.ui:textinput(t); self.dirty = true end end
function AnimEditor:keypressed(key)
    if self.ui and self.ui.focus then
        self.ui:keypressed(key)
        if key == "backspace" then self.dirty = true end
    end
end

----------------------------------------------------------------------
function AnimEditor:draw()
    local w, h = love.graphics.getDimensions()
    Skin.screenBg()

    love.graphics.setColor(0.1, 0.12, 0.13)
    love.graphics.rectangle("fill", 0, 0, LW, h)
    love.graphics.setColor(1, 1, 1)
    love.graphics.print("Animações", 10, 12)
    love.graphics.setScissor(0, 40, LW, h - 40)
    for i = 1, MAX do
        local ry = 40 + (i - 1) * ROW - self.scroll
        if ry > -ROW and ry < h then
            if i == self.selected then
                love.graphics.setColor(0.2, 0.55, 0.5); love.graphics.rectangle("fill", 0, ry, LW, ROW)
            end
            local d = self.defs[i]
            local nm = (d and d.name ~= "" and d.name) or "-"
            love.graphics.setColor(d and d.name ~= "" and 1 or 0.5, 1, 1)
            love.graphics.print(i .. ": " .. nm, 8, ry + 3)
        end
    end
    love.graphics.setScissor()
    love.graphics.setColor(1, 1, 1)

    if not self.loaded then love.graphics.print(self.status, LW + 30, 60); return end

    local x1 = LW + 30
    love.graphics.print("EDITOR DE ANIMAÇÃO  —  #" .. self.selected, x1, 12)
    if self.dirty then
        love.graphics.setColor(1, 0.7, 0.3); love.graphics.print("* nao salvo", x1 + 250, 12); love.graphics.setColor(1, 1, 1)
    end
    local cur = self:gather()
    -- tempo de preview que CICLA: mostra tocar -> travar -> reiniciar (senão o
    -- hold congelaria pra sempre, já que getTime() é tempo absoluto).
    local period = 0
    for L = 1, 2 do
        local fr = math.max(1, cur.frames[L] or 1)
        local lp = math.max(1, cur.loopCount[L] or 1)
        period = math.max(period, fr * lp * ((cur.loopTime[L] or 100) / 1000))
        local hm = (cur.holdMs and cur.holdMs[L] or 0) / 1000
        if hm > 0 then period = math.max(period, hm + 1.5) end -- 1.5s mostrando o frame travado
    end
    if period <= 0 then period = 1 end
    local t = love.timer.getTime() % period

    -- preview combinado (as 2 camadas, como no jogo) no canto sup. direito
    love.graphics.setColor(0.25, 0.3, 0.35)
    love.graphics.rectangle("line", w - 150, 60, 120, 120)
    love.graphics.setColor(0.6, 0.7, 0.8); love.graphics.print("Preview", w - 130, 42); love.graphics.setColor(1, 1, 1)
    Anim.drawDef(cur, w - 90, 120, t, 1.4)

    for layer = 1, 2 do
        local y = 110 + (layer - 1) * 250
        local sprite = cur.sprite[layer]
        local frames = math.max(1, cur.frames[layer])
        love.graphics.setColor(0.6, 0.9, 0.9)
        love.graphics.print(("Camada %d  (%s)"):format(layer - 1, layer == 1 and "abaixo do player" or "acima do player"), x1, y)
        love.graphics.setColor(1, 1, 1)

        -- tira de frames (com os retângulos reais) + dimensões. Arraste p/ ajustar.
        local sy = y + 64
        local ox = (cur.offsetX and cur.offsetX[layer]) or 0
        local oy = (cur.offsetY and cur.offsetY[layer]) or 0
        local sp = (cur.spacing and cur.spacing[layer]) or 0
        -- offsets por quadro desta camada (frame int -> {dx,dy}) + quadro selecionado
        local fmap = {}
        for k, fo in pairs(cur.frameOff or {}) do
            local L, F = k:match("^(%d+):(%d+)$")
            if L and tonumber(L) == layer then fmap[tonumber(F)] = fo end
        end
        local sel = (self.dragMode == "frame" and self.selLayer == layer) and self.selFrame or nil
        local sw, sh, dw, dh, sc = Anim.drawSheet(sprite, x1, sy, 520, 110, frames, ox, oy, sp, fmap, sel)
        if sw then
            local fwBox = math.max(1, math.floor((sw - ox - (frames - 1) * sp) / frames))
            self.sheetBox[layer] = { x = x1, y = sy, w = dw, h = dh, scale = sc,
                fw = fwBox, frames = frames, offX = ox, spacing = sp }
            love.graphics.setColor(self.dragLayer == layer and 1 or 0.4, 0.7, 1, 0.9)
            love.graphics.rectangle("line", x1, sy, dw, dh)
            love.graphics.setColor(0.7, 0.8, 0.9)
            local fw = math.max(1, math.floor((sw - ox - (frames - 1) * sp) / frames))
            love.graphics.print(("sprite %d: %dx%d  frame %dx%d  (%d q)  off %d,%d esp %d"):format(
                sprite, sw, sh, fw, sh - oy, frames, ox, oy, sp), x1, sy + dh + 6)
            love.graphics.setColor(1, 1, 1)
            -- preview animado da camada, numa coluna FIXA à direita (longe da tira)
            local px = w - 110
            love.graphics.setColor(0.25, 0.3, 0.35)
            love.graphics.rectangle("line", px - 60, sy - 4, 120, 100)
            love.graphics.setColor(0.6, 0.7, 0.8); love.graphics.print("no jogo", px - 56, sy - 22); love.graphics.setColor(1, 1, 1)
            Anim.drawLayer(cur, layer, px, sy + 46, t, 1.2)
        else
            self.sheetBox[layer] = nil
            love.graphics.setColor(0.55, 0.55, 0.6)
            love.graphics.print(sprite > 0 and ("sprite " .. sprite .. " não encontrado") or "sem sprite (Sprite=0)", x1, sy + 30)
            love.graphics.setColor(1, 1, 1)
        end
    end

    self.ui:draw()

    love.graphics.setColor(0.7, 1, 0.7); love.graphics.print(self.status, x1, h - 24)
    love.graphics.setColor(0.6, 0.6, 0.75)
    love.graphics.print("Frames = qtd de quadros  |  ms/frame = velocidade  |  Trava frame + Trava após ms = congela no quadro (0-based)  |  INSERT/ESC volta", x1, h - 44)
    love.graphics.setColor(1, 1, 1)
    Picker.draw() -- seletor de som por cima do editor
end

return AnimEditor
