-- Editor de Sprite: define, por NÚMERO de sprite (assets/characters/N.*), a
-- GRADE de quadros (colunas x linhas) e a ALTURA NA TELA de cada quadro, sem
-- mexer no arquivo de imagem. A def é sincronizada pelo servidor (igual aos
-- editores de NPC/item/anim), então spritesheets grandes (ex. 1254x1254) passam
-- a ser desenhados no tamanho certo para todos, mantendo a qualidade original.
--
-- Preview ao vivo na ESCALA REAL do jogo, em cima de um tile de 32px de
-- referência, pra você ver na hora o tamanho que o personagem terá.
--
-- Extras (opcional): importar uma imagem externa como novo número e exportar
-- uma cópia já redimensionada (caso queira um arquivo fisicamente menor).

local W = require("src.widgets")
local Skin = require("src.skin")
local Gfx = require("src.gfx")
local Sprite = require("src.sprite")

local MAX = 1000          -- = MaxSprites no servidor
local LW = 230            -- largura do painel esquerdo (lista)
local ROW = 22
local CHARS_DIR = "assets/characters"

local SpriteEditor = {}
SpriteEditor.__index = SpriteEditor

----------------------------------------------------------------------
-- (de)serialização — MESMA ordem do servidor (writeSpriteDef/readSpriteDef)
----------------------------------------------------------------------
function SpriteEditor.readDef(b)
    local d = {}
    d.num = b:readInt32(); d.cols = b:readInt32(); d.rows = b:readInt32(); d.displayH = b:readInt32()
    d.walkFrames = b:readInt32(); d.frameMs = b:readInt32(); d.idleCol = b:readInt32(); d.attackCol = b:readInt32()
    d.offsetX = b:readInt32(); d.offsetY = b:readInt32()
    d.frameW = b:readInt32(); d.frameH = b:readInt32(); d.spacingX = b:readInt32(); d.spacingY = b:readInt32()
    local n = b:readInt32()
    if n and n > 0 then
        d.frameOff = {}
        for _ = 1, n do
            local col, row, dx, dy, flip = b:readInt32(), b:readInt32(), b:readInt32(), b:readInt32(), b:readInt32()
            d.frameOff[Sprite.frameKey(col, row)] = { dx = dx, dy = dy, flipX = flip == 1 }
        end
    end
    return d
end

function SpriteEditor.writeDef(b, d)
    b:writeInt32(d.num); b:writeInt32(d.cols or 0); b:writeInt32(d.rows or 0); b:writeInt32(d.displayH or 0)
    b:writeInt32(d.walkFrames or 0); b:writeInt32(d.frameMs or 0)
    b:writeInt32(d.idleCol == nil and -1 or d.idleCol); b:writeInt32(d.attackCol == nil and -1 or d.attackCol)
    b:writeInt32(d.offsetX or 0); b:writeInt32(d.offsetY or 0)
    b:writeInt32(d.frameW or 0); b:writeInt32(d.frameH or 0); b:writeInt32(d.spacingX or 0); b:writeInt32(d.spacingY or 0)
    -- offsets por quadro (lista: col,row,dx,dy,flipX). Ignora os sem ajuste.
    local list = {}
    for key, fo in pairs(d.frameOff or {}) do
        local dx, dy = math.floor((fo.dx or 0) + 0.5), math.floor((fo.dy or 0) + 0.5)
        local flip = fo.flipX and 1 or 0
        if dx ~= 0 or dy ~= 0 or flip ~= 0 then
            local c, r = key:match("^(%d+):(%d+)$")
            if c then list[#list + 1] = { tonumber(c), tonumber(r), dx, dy, flip } end
        end
    end
    b:writeInt32(#list)
    for _, e in ipairs(list) do
        b:writeInt32(e[1]); b:writeInt32(e[2]); b:writeInt32(e[3]); b:writeInt32(e[4]); b:writeInt32(e[5])
    end
end

----------------------------------------------------------------------
-- helpers de arquivo
----------------------------------------------------------------------
-- números de sprite que existem como arquivo em assets/characters/ (N.ext)
local function scanFileNums()
    local set = {}
    local ok, items = pcall(love.filesystem.getDirectoryItems, CHARS_DIR)
    if ok and items then
        for _, name in ipairs(items) do
            local n = tonumber(name:match("^(%d+)%.%w+$"))
            if n then set[n] = true end
        end
    end
    return set
end

local function nextFreeNum(fileSet)
    local max = 0
    for n in pairs(fileSet) do if n > max then max = n end end
    return max + 1
end

----------------------------------------------------------------------
-- Constructor
----------------------------------------------------------------------
function SpriteEditor.new(api)
    local self = setmetatable({}, SpriteEditor)
    self.api = api or {}        -- { saveSprite = fn(def) }
    self.defs = {}              -- [num] = { num, cols, rows, displayH } (do servidor)
    self.nums = {}              -- números candidatos na lista (arquivos + defs)
    self.sel = 1
    self.scroll = 0
    self.rec = nil              -- imagem do sprite selecionado
    self.cols, self.rows, self.displayH = 4, 4, 0
    self.walkFrames, self.frameMs, self.idleCol, self.attackCol = 4, 80, 0, 3
    self.offsetX, self.offsetY = 0, 0
    self.frameW, self.frameH = 0, 0     -- 0 = auto (sheet/cols|rows)
    self.spacingX, self.spacingY = 0, 0
    self.frameOff = {}          -- [ "col:row" ] = { dx, dy }  (ajuste por quadro)
    self.tab = "layout"         -- "layout" | "frames"
    self.dragTarget = "sheet"   -- "sheet" (folha toda) | "frame" (1 quadro)
    self.selCol, self.selRow = 0, 0
    self.dragging = false       -- arrastando a imagem sob o grid
    self.sheetBox = nil         -- geometria do preview da folha (p/ drag)
    self.previewDir = Sprite.DIR.DOWN
    self.previewMoving = true
    self.status = "Selecione um sprite na lista."
    self.fileSet = {}
    self.fImport = nil
    self:rebuildNums()
    self:select(self.sel)
    return self
end

-- recebe o catálogo de defs do servidor
function SpriteEditor:setDefs(list)
    self.defs = list or {}
    Sprite.setDefs(self.defs) -- garante que o jogo use a MESMA tabela (online/offline)
    self:rebuildNums()
    self:select(self.sel)
    self.status = "Catálogo de sprites carregado."
end

-- monta a lista de números: união de arquivos existentes e defs salvas
function SpriteEditor:rebuildNums()
    self.fileSet = scanFileNums()
    local set = {}
    for n in pairs(self.fileSet) do set[n] = true end
    for n in pairs(self.defs) do set[n] = true end
    if self.sel then set[self.sel] = true end
    local list = {}
    for n in pairs(set) do list[#list + 1] = n end
    table.sort(list)
    if #list == 0 then list = { 1 } end
    self.nums = list
end

-- índice do número selecionado dentro de self.nums (p/ navegação <</>>)
function SpriteEditor:selIndex()
    for i, n in ipairs(self.nums) do if n == self.sel then return i end end
    return 1
end

function SpriteEditor:select(num)
    self.sel = math.max(1, math.min(MAX, num or 1))
    self.rec = Sprite.load(self.sel)

    -- valores dos campos: lê o layout JÁ RESOLVIDO (def + automático mesclados),
    -- então os campos sempre mostram números concretos.
    local def = self.defs[self.sel]
    local layout = self.rec and Sprite.layout(self.rec, self.sel) or nil
    if layout then
        self.cols, self.rows = layout.cols, layout.rows
        self.displayH = math.floor(layout.fh * layout.scale + 0.5)
        self.walkFrames = layout.walkFrames
        self.frameMs = math.floor(layout.frameTime * 1000 + 0.5)
        self.idleCol, self.attackCol = layout.idleCol, layout.attackCol
        self.offsetX, self.offsetY = layout.offsetX, layout.offsetY
        self.frameW, self.frameH = layout.fw, layout.fh
        self.spacingX, self.spacingY = layout.spacingX, layout.spacingY
    else
        self.cols, self.rows, self.displayH = 4, 4, 64
        self.walkFrames, self.frameMs, self.idleCol, self.attackCol = 4, 80, 0, 3
        self.offsetX, self.offsetY = 0, 0
        self.frameW, self.frameH, self.spacingX, self.spacingY = 32, 32, 0, 0
    end
    -- cópia dos offsets por quadro (edita separado até salvar)
    self.frameOff = {}
    if def and def.frameOff then
        for k, fo in pairs(def.frameOff) do self.frameOff[k] = { dx = fo.dx or 0, dy = fo.dy or 0, flipX = fo.flipX } end
    end
    self.selCol = math.min(self.selCol, self.cols - 1)
    self.selRow = math.min(self.selRow, self.rows - 1)

    if self.rec then
        self.status = ("Sprite %d  —  %dx%d%s"):format(self.sel, self.rec.w, self.rec.h,
            def and "  (def salva)" or "  (automático)")
    else
        self.status = ("Sprite %d: sem imagem em %s/%d.*"):format(self.sel, CHARS_DIR, self.sel)
    end
    self:buildUI()
end

-- layout calculado a partir dos VALORES EM EDIÇÃO (reflete mudanças não salvas)
function SpriteEditor:editLayout()
    if not self.rec then return nil end
    local cols = math.max(1, self.cols)
    local rows = math.max(1, self.rows)
    local fw = (self.frameW and self.frameW > 0) and self.frameW or math.max(1, math.floor(self.rec.w / cols))
    local fh = (self.frameH and self.frameH > 0) and self.frameH or math.max(1, math.floor(self.rec.h / rows))
    local dh = self.displayH > 0 and self.displayH or fh
    -- mesmas regras de fallback automático do jogo (Sprite.layout), p/ o preview
    -- bater com o que o jogo desenha: campo 0/-1 = automático pela qtd de colunas.
    local walk = (self.walkFrames and self.walkFrames > 0) and self.walkFrames or (cols >= 2 and cols or 0)
    local idle = (self.idleCol and self.idleCol >= 0) and self.idleCol or 0
    local atk  = (self.attackCol and self.attackCol >= 0) and self.attackCol or (cols >= 2 and cols - 1 or -1)
    return {
        cols = cols, rows = rows, fw = fw, fh = fh, scale = dh / fh,
        idleCol = idle,
        walkFrames = walk,
        frameTime = math.max(0.01, (self.frameMs or 80) / 1000),
        attackCol = atk,
        offsetX = self.offsetX or 0, offsetY = self.offsetY or 0,
        spacingX = self.spacingX or 0, spacingY = self.spacingY or 0,
        frameOff = self.frameOff,
    }
end

----------------------------------------------------------------------
-- UI
----------------------------------------------------------------------
-- campo numérico  [-] [valor] [+]  com callback ao mudar
function SpriteEditor:numCtl(ui, x, y, label, value, minv, step, onChange)
    step = step or 1
    local f = ui:field(x + 24, y, 56, 22, label, value or 0, true)
    ui:button(x, y, 22, 22, "-", function()
        f.value = tostring(math.max(minv or 0, W.num(f, 0) - step)); if onChange then onChange() end
    end)
    ui:button(x + 82, y, 22, 22, "+", function()
        f.value = tostring(W.num(f, 0) + step); if onChange then onChange() end
    end)
    return f
end

function SpriteEditor:buildUI()
    local ui = W.newManager(); self.ui = ui
    local x1 = LW + 24
    local function sync()
        -- aplica os campos no estado pra o preview atualizar ao vivo
        if self.fCols then self.cols = math.max(1, W.num(self.fCols, self.cols)) end
        if self.fRows then self.rows = math.max(1, W.num(self.fRows, self.rows)) end
        if self.fFrameW then self.frameW = math.max(1, W.num(self.fFrameW, self.frameW)) end
        if self.fFrameH then self.frameH = math.max(1, W.num(self.fFrameH, self.frameH)) end
        if self.fSpX then self.spacingX = math.max(0, W.num(self.fSpX, self.spacingX)) end
        if self.fSpY then self.spacingY = math.max(0, W.num(self.fSpY, self.spacingY)) end
        if self.fH then self.displayH = math.max(0, W.num(self.fH, self.displayH)) end
        if self.fWalk then self.walkFrames = math.max(0, W.num(self.fWalk, self.walkFrames)) end
        if self.fMs then self.frameMs = math.max(10, W.num(self.fMs, self.frameMs)) end
        if self.fIdle then self.idleCol = math.max(0, W.num(self.fIdle, self.idleCol)) end
        if self.fAtk then self.attackCol = W.num(self.fAtk, self.attackCol) end
        if self.fOffX then self.offsetX = W.num(self.fOffX, self.offsetX) end
        if self.fOffY then self.offsetY = W.num(self.fOffY, self.offsetY) end
    end
    self.sync = sync
    -- mudar Cols/Linhas re-deriva o tamanho do quadro (caminho simples 4x4 etc.)
    local function regrid()
        sync()
        if self.rec then
            self.frameW = math.max(1, math.floor(self.rec.w / math.max(1, self.cols)))
            self.frameH = math.max(1, math.floor(self.rec.h / math.max(1, self.rows)))
            if self.fFrameW then self.fFrameW.value = tostring(self.frameW) end
            if self.fFrameH then self.fFrameH.value = tostring(self.frameH) end
        end
        -- defaults de animação coerentes com a nova grade: TODAS as colunas são
        -- frames de andar (4 cols → 4 frames), parado na 1ª, ataque na última.
        local c = self.cols
        self.walkFrames = c >= 2 and c or 0
        self.idleCol = 0
        self.attackCol = c >= 2 and c - 1 or -1
        if self.fWalk then self.fWalk.value = tostring(self.walkFrames) end
        if self.fIdle then self.fIdle.value = tostring(self.idleCol) end
        if self.fAtk then self.fAtk.value = tostring(self.attackCol) end
    end

    -- navegação e ações principais
    local topY = 38
    ui:button(x1, topY, 30, 24, "<<", function()
        local i = self:selIndex(); if i > 1 then self:select(self.nums[i - 1]) end
    end)
    ui:button(x1 + 34, topY, 30, 24, ">>", function()
        local i = self:selIndex(); if i < #self.nums then self:select(self.nums[i + 1]) end
    end)
    self.fGoto = ui:field(x1 + 78, topY, 54, 24, "Ir p/ #", self.sel, true)
    ui:button(x1 + 136, topY, 42, 24, "Ir", function() self:select(W.num(self.fGoto, self.sel)) end)
    ui:button(x1 + 198, topY, 120, 26, "SALVAR", function() sync(); self:save() end)
    ui:button(x1 + 326, topY, 138, 26, "Auto/limpar", function() self:clearDef() end)
    ui:button(x1 + 472, topY, 170, 26, "Exportar redim.", function() sync(); self:exportResized() end)

    self.fImport = ui:field(x1 + 660, topY, 260, 24, "Importar imagem", self.fImport and self.fImport.value or "")
    ui:button(x1 + 928, topY, 76, 24, "Importar", function() self:importFile(self.fImport.value) end)

    local c1, c2, c3, c4 = x1, x1 + 126, x1 + 252, x1 + 378
    local tabY = 72
    local bLayout = ui:button(x1, tabY, 92, 24, "Layout", function() self.tab = "layout"; self:buildUI() end)
    local bFrames = ui:button(x1 + 98, tabY, 92, 24, "Frames", function()
        self.tab = "frames"
        self.dragTarget = "frame"
        self:buildUI()
    end)
    bLayout.active = self.tab == "layout"
    bFrames.active = self.tab == "frames"

    if self.tab == "frames" then
        local fy = 122
        ui:label(x1, fy - 20, "Animação do personagem")
        self.fWalk = self:numCtl(ui, c1, fy, "Passos", self.walkFrames, 0, 1, sync)
        self.fMs   = self:numCtl(ui, c2, fy, "ms", self.frameMs, 10, 10, sync)
        self.fIdle = self:numCtl(ui, c3, fy, "Parado", self.idleCol, 0, 1, sync)
        self.fAtk  = self:numCtl(ui, c4, fy, "Ataque", self.attackCol, -1, 1, sync)

        fy = fy + 52
        ui:label(x1, fy - 18, "Quadro selecionado")
        self.fSelCol = self:numCtl(ui, c1, fy, "Col", self.selCol, 0, 1, function()
            self.selCol = math.max(0, math.min(self.cols - 1, W.num(self.fSelCol, self.selCol)))
            if self.fSelCol then self.fSelCol.value = tostring(self.selCol) end
        end)
        self.fSelRow = self:numCtl(ui, c2, fy, "Linha", self.selRow, 0, 1, function()
            self.selRow = math.max(0, math.min(self.rows - 1, W.num(self.fSelRow, self.selRow)))
            if self.fSelRow then self.fSelRow.value = tostring(self.selRow) end
        end)
        ui:button(c3, fy, 104, 22, "Zerar quadro", function()
            self.frameOff[Sprite.frameKey(self.selCol, self.selRow)] = nil
        end)
        local fk = Sprite.frameKey(self.selCol, self.selRow)
        local fb = ui:button(c4, fy, 110, 22, "Espelhar L/R", function()
            local fo = self.frameOff[fk] or { dx = 0, dy = 0 }
            fo.flipX = not fo.flipX
            self.frameOff[fk] = fo
        end)
        fb.active = self.frameOff[fk] and self.frameOff[fk].flipX

        fy = fy + 44
        local sheetBtn = ui:button(x1, fy, 136, 24, "Arrastar folha", function()
            self.dragTarget = "sheet"; self:buildUI()
        end)
        local frameBtn = ui:button(x1 + 146, fy, 148, 24, "Arrastar quadro", function()
            self.dragTarget = "frame"; self:buildUI()
        end)
        sheetBtn.active = self.dragTarget == "sheet"
        frameBtn.active = self.dragTarget == "frame"
        ui:label(x1 + 308, fy + 4, "Clique um frame na folha e arraste para ajustar o recorte.")
        return
    end

    -- grade e recorte
    local gy = 116
    ui:label(x1, gy - 20, "Grade e recorte")
    self.fCols   = self:numCtl(ui, c1, gy, "Cols", self.cols, 1, 1, regrid)
    self.fRows   = self:numCtl(ui, c2, gy, "Linhas", self.rows, 1, 1, regrid)
    self.fFrameW = self:numCtl(ui, c3, gy, "Larg", self.frameW, 1, 1, sync)
    self.fFrameH = self:numCtl(ui, c4, gy, "Alt", self.frameH, 1, 1, sync)

    local sy2 = 164
    ui:label(x1, sy2 - 20, "Espaçamento e offset")
    self.fSpX  = self:numCtl(ui, c1, sy2, "EspX", self.spacingX, 0, 1, sync)
    self.fSpY  = self:numCtl(ui, c2, sy2, "EspY", self.spacingY, 0, 1, sync)
    self.fOffX = self:numCtl(ui, c3, sy2, "OffX", self.offsetX, -99999, 1, sync)
    self.fOffY = self:numCtl(ui, c4, sy2, "OffY", self.offsetY, -99999, 1, sync)
    ui:button(x1 + 504, sy2, 58, 22, "Zerar", function()
        self.offsetX, self.offsetY = 0, 0
        self.fOffX.value = "0"; self.fOffY.value = "0"
    end)

    -- altura na tela
    local hy = 212
    ui:label(x1, hy - 20, "Altura no jogo")
    self.fH = self:numCtl(ui, x1, hy, "px", self.displayH, 0, 4, sync)
    local presets = { 32, 48, 64, 96, 128 }
    for i, p in ipairs(presets) do
        ui:button(x1 + 126 + (i - 1) * 54, hy, 48, 22, p .. "px", function()
            self.displayH = p; self.fH.value = tostring(p)
        end)
    end

    -- animação (como o editor de animações: passos + velocidade + colunas)
    local ny = 260
    ui:label(x1, ny - 20, "Animação")
    self.fWalk = self:numCtl(ui, c1, ny, "Passos", self.walkFrames, 0, 1, sync)
    self.fMs   = self:numCtl(ui, c2, ny, "ms", self.frameMs, 10, 10, sync)
    self.fIdle = self:numCtl(ui, c3, ny, "Parado", self.idleCol, 0, 1, sync)
    self.fAtk  = self:numCtl(ui, c4, ny, "Ataque", self.attackCol, -1, 1, sync)

    -- controles do preview: direção + parado/andando
    local py = 308
    ui:label(x1, py - 20, "Preview")
    local dirs = { { "Baixo", Sprite.DIR.DOWN }, { "Cima", Sprite.DIR.UP }, { "Esq", Sprite.DIR.LEFT }, { "Dir", Sprite.DIR.RIGHT } }
    for i, dd in ipairs(dirs) do
        local b = ui:button(x1 + (i - 1) * 58, py, 54, 24, dd[1], function() self.previewDir = dd[2]; self:buildUI() end)
        b.active = (self.previewDir == dd[2])
    end
    local mv = ui:button(x1 + 246, py, 96, 24, self.previewMoving and "Andando" or "Parado", function()
        self.previewMoving = not self.previewMoving; self:buildUI()
    end)
    mv.active = self.previewMoving

    -- alvo do arraste na folha: a folha inteira (offset global) ou 1 quadro
    local dy2 = 350
    local dt = ui:button(x1, dy2, 178, 24,
        self.dragTarget == "frame" and ("Arrastar: quadro (%d,%d)"):format(self.selCol, self.selRow) or "Arrastar: folha toda",
        function() self.dragTarget = (self.dragTarget == "frame") and "sheet" or "frame"; self:buildUI() end)
    dt.active = (self.dragTarget == "frame")
    if self.dragTarget == "frame" then
        ui:button(x1 + 188, dy2, 100, 24, "Zerar quadro", function()
            self.frameOff[Sprite.frameKey(self.selCol, self.selRow)] = nil
        end)
        local fk = Sprite.frameKey(self.selCol, self.selRow)
        local flipped = self.frameOff[fk] and self.frameOff[fk].flipX
        local fb = ui:button(x1 + 298, dy2, 110, 24, "Espelhar L/R", function()
            local fo = self.frameOff[fk] or { dx = 0, dy = 0 }
            fo.flipX = not fo.flipX
            self.frameOff[fk] = fo
        end)
        fb.active = flipped == true
    end
end

----------------------------------------------------------------------
-- Ações
----------------------------------------------------------------------
function SpriteEditor:gather()
    return {
        num = self.sel, cols = self.cols, rows = self.rows, displayH = self.displayH,
        walkFrames = self.walkFrames, frameMs = self.frameMs,
        idleCol = self.idleCol, attackCol = self.attackCol,
        offsetX = self.offsetX, offsetY = self.offsetY,
        frameW = self.frameW, frameH = self.frameH, spacingX = self.spacingX, spacingY = self.spacingY,
        frameOff = self.frameOff,
    }
end

function SpriteEditor:save()
    local d = self:gather()
    self.defs[self.sel] = d
    Sprite.setDefs(self.defs) -- jogo reflete na hora (mesma tabela)
    if self.api.saveSprite then self.api.saveSprite(d) end
    self:rebuildNums()
    self.status = ("Sprite %d salvo: %dx%d, altura %dpx (escala %.2f)."):format(
        self.sel, self.cols, self.rows, self.displayH, (self:editLayout() or { scale = 1 }).scale)
end

function SpriteEditor:clearDef()
    self.defs[self.sel] = nil
    Sprite.setDefs(self.defs)
    if self.api.saveSprite then
        self.api.saveSprite({ num = self.sel, cols = 0, rows = 0, displayH = 0,
            walkFrames = 0, frameMs = 0, idleCol = -1, attackCol = -1, offsetX = 0, offsetY = 0,
            frameW = 0, frameH = 0, spacingX = 0, spacingY = 0 })
    end
    self:select(self.sel) -- recarrega valores automáticos
    self.status = ("Sprite %d voltou ao modo automático."):format(self.sel)
end

-- exporta uma cópia já no tamanho de exibição (frame = displayH), com fundo
-- transparente (aplica o color-key da imagem original). Salva no próximo número.
function SpriteEditor:exportResized()
    if not self.rec then self.status = "Sem imagem para exportar."; return end
    local lay = self:editLayout()
    local scale = lay.scale
    local tw = math.max(1, math.floor(self.rec.w * scale + 0.5))
    local th = math.max(1, math.floor(self.rec.h * scale + 0.5))

    local canvas = love.graphics.newCanvas(tw, th)
    local prev = love.graphics.getCanvas()
    love.graphics.setCanvas(canvas)
    love.graphics.clear(0, 0, 0, 0)
    self.rec.image:setFilter("linear", "linear")
    Gfx.useKey(self.rec) -- descarta o fundo (BMP/PNG sem alpha) -> transparente
    love.graphics.setColor(1, 1, 1)
    love.graphics.draw(self.rec.image, 0, 0, 0, scale, scale)
    Gfx.clear()
    self.rec.image:setFilter("nearest", "nearest")
    love.graphics.setCanvas(prev)

    local num = nextFreeNum(scanFileNums())
    local savePath = CHARS_DIR .. "/" .. num .. ".png"
    local ok = pcall(function()
        local png = canvas:newImageData():encode("png")
        love.filesystem.write(savePath, png)
    end)
    if ok then
        Gfx.cache[savePath] = nil
        self:rebuildNums()
        self.status = ("Cópia exportada como sprite %d (%dx%d). Salvo em %s do LÖVE.")
            :format(num, tw, th, "save dir")
    else
        self.status = "Erro ao exportar cópia."
    end
end

-- importa um arquivo externo (caminho absoluto) como novo número em characters/
function SpriteEditor:importFile(path)
    if not path or path == "" then self.status = "Informe o caminho do arquivo."; return end
    local dir = path:match("^(.*)[/\\][^/\\]+$")
    local name = path:match("[^/\\]+$")
    local ext = name and name:match("(%.%w+)$")
    if not (dir and name and ext) then self.status = "Caminho inválido."; return end
    pcall(love.filesystem.unmount, "spimport")
    local okM = pcall(love.filesystem.mount, dir, "spimport")
    if not okM then self.status = "Não consegui acessar a pasta: " .. dir; return end
    local data = love.filesystem.read("spimport/" .. name)
    pcall(love.filesystem.unmount, "spimport")
    if not data then self.status = "Não consegui ler o arquivo."; return end

    local num = nextFreeNum(scanFileNums())
    local savePath = CHARS_DIR .. "/" .. num .. ext:lower()
    local ok = pcall(love.filesystem.write, savePath, data)
    if ok then
        Gfx.cache[savePath] = nil
        self:rebuildNums()
        self:select(num)
        self.status = ("Importado como sprite %d (%s). Salvo no save dir do LÖVE."):format(num, name)
    else
        self.status = "Erro ao salvar a importação."
    end
end

----------------------------------------------------------------------
-- Input
----------------------------------------------------------------------
function SpriteEditor:inList(mx) return mx < LW end

function SpriteEditor:mousepressed(mx, my, btn)
    if self:inList(mx) then
        if btn == 1 and my >= 40 then
            local idx = math.floor((my - 40 + self.scroll) / ROW) + 1
            if idx >= 1 and idx <= #self.nums then self:select(self.nums[idx]) end
        end
        return
    end
    -- arrastar na folha: a imagem inteira (offset global) ou 1 quadro (frameOff)
    local b = self.sheetBox
    if btn == 1 and b and mx >= b.x and mx < b.x + b.w and my >= b.y and my < b.y + b.h then
        if self.dragTarget == "frame" and b.stepx and b.stepx > 0 then
            -- seleciona o quadro sob o cursor (pela célula-base da grade)
            local col = math.floor((mx - b.x) / b.stepx)
            local row = math.floor((my - b.y) / b.stepy)
            self.selCol = math.max(0, math.min(self.cols - 1, col))
            self.selRow = math.max(0, math.min(self.rows - 1, row))
            self:buildUI()
        end
        self.dragging = true
        return
    end
    if self.ui then self.ui:mousepressed(mx, my, btn) end
    if self.sync then self.sync() end
end

function SpriteEditor:mousemoved(mx, my, dx, dy)
    if not (self.dragging and self.sheetBox) then return end
    local sc = self.sheetBox.scale
    if not (sc and sc > 0) then return end
    if self.dragTarget == "frame" then
        -- a janela de recorte do quadro segue o mouse (frameOff += delta)
        local key = Sprite.frameKey(self.selCol, self.selRow)
        local fo = self.frameOff[key] or { dx = 0, dy = 0 }
        self.frameOff[key] = fo
        fo.dx = math.floor(fo.dx + (dx or 0) / sc + 0.5)
        fo.dy = math.floor(fo.dy + (dy or 0) / sc + 0.5)
    else
        -- a imagem segue o mouse (offset global -= delta)
        self.offsetX = math.floor(self.offsetX - (dx or 0) / sc + 0.5)
        self.offsetY = math.floor(self.offsetY - (dy or 0) / sc + 0.5)
        if self.fOffX then self.fOffX.value = tostring(self.offsetX) end
        if self.fOffY then self.fOffY.value = tostring(self.offsetY) end
    end
end

function SpriteEditor:mousereleased(_, _, btn)
    if btn == 1 then self.dragging = false end
end

function SpriteEditor:wheelmoved(_, dy)
    local mx = love.mouse.getX()
    if self:inList(mx) then
        local _, h = love.graphics.getDimensions()
        local maxScroll = math.max(0, #self.nums * ROW - (h - 40))
        self.scroll = math.max(0, math.min(self.scroll - dy * ROW * 3, maxScroll))
    end
end

function SpriteEditor:textinput(t) if self.ui then self.ui:textinput(t) end end

function SpriteEditor:keypressed(key)
    if self.ui and self.ui.focus then
        self.ui:keypressed(key)
        if self.sync then self.sync() end
        if self.fSelCol then
            self.selCol = math.max(0, math.min(self.cols - 1, W.num(self.fSelCol, self.selCol)))
            self.fSelCol.value = tostring(self.selCol)
        end
        if self.fSelRow then
            self.selRow = math.max(0, math.min(self.rows - 1, W.num(self.fSelRow, self.selRow)))
            self.fSelRow.value = tostring(self.selRow)
        end
    end
end

----------------------------------------------------------------------
-- Draw
----------------------------------------------------------------------
local function checker(x, y, w, h)
    for cy = 0, math.floor(h / 16) do
        for cx = 0, math.floor(w / 16) do
            love.graphics.setColor((cx + cy) % 2 == 0 and 0.22 or 0.17, 0.2, 0.24)
            love.graphics.rectangle("fill", x + cx * 16, y + cy * 16, math.min(16, w - cx * 16), math.min(16, h - cy * 16))
        end
    end
end

function SpriteEditor:draw()
    local w, h = love.graphics.getDimensions()
    Skin.screenBg()

    -- painel esquerdo: lista de números
    love.graphics.setColor(0.1, 0.12, 0.13)
    love.graphics.rectangle("fill", 0, 0, LW, h)
    love.graphics.setColor(1, 1, 1)
    love.graphics.print("Sprites", 10, 12)
    love.graphics.print(("%d itens"):format(#self.nums), LW - 90, 12)
    love.graphics.setScissor(0, 40, LW, h - 40)
    for i = 1, #self.nums do
        local n = self.nums[i]
        local ry = 40 + (i - 1) * ROW - self.scroll
        if ry > -ROW and ry < h then
            if n == self.sel then
                love.graphics.setColor(0.2, 0.55, 0.5); love.graphics.rectangle("fill", 0, ry, LW, ROW)
            end
            local hasImg = self.fileSet[n]
            local hasDef = self.defs[n] ~= nil
            love.graphics.setColor(hasImg and 1 or 0.5, 1, hasDef and 0.5 or 1)
            love.graphics.print(("%d%s%s"):format(n, hasImg and "" or "  (sem img)", hasDef and "  *" or ""), 8, ry + 3)
        end
    end
    love.graphics.setScissor()
    love.graphics.setColor(1, 1, 1)

    local x1 = LW + 24
    love.graphics.print("EDITOR DE SPRITE  —  #" .. self.sel, x1, 12)

    -- UI (campos/botões)
    if self.ui then self.ui:draw() end

    local lay = self:editLayout()

    -- preview ao vivo na ESCALA REAL do jogo, sobre um tile de 32px
    do
        local bx, by = x1, self.tab == "frames" and 244 or 398
        local bw, bh = 360, math.max(180, math.min(self.tab == "frames" and 360 or 282, h - by - 86))
        love.graphics.setColor(0.6, 0.7, 0.8); love.graphics.print("Tamanho no jogo (1 tile = 32px):", bx, by - 20)
        love.graphics.setColor(1, 1, 1)
        checker(bx, by, bw, bh)
        love.graphics.setColor(0.4, 0.7, 1, 0.85); love.graphics.rectangle("line", bx, by, bw, bh)

        if self.rec and lay then
            -- chão: 3 tiles de referência centrados na base
            local groundY = by + bh - 30
            local cxp = bx + bw / 2
            for t = -1, 1 do
                love.graphics.setColor(0.3, 0.35, 0.4, 0.6)
                love.graphics.rectangle("line", cxp - 16 + t * 32, groundY, 32, 32)
            end
            -- sprite animado na escala real, pés no topo do tile central
            local tm = love.timer.getTime()
            local col, row = Sprite.frameIndex(lay, self.previewDir, self.previewMoving, false, tm)
            local q = Sprite.quadOf(self.rec, lay, col, row)
            local dw, dh = lay.fw * lay.scale, lay.fh * lay.scale
            local flip = Sprite.frameFlipX(lay, col, row)
            local s = lay.scale
            local baseX = cxp - dw / 2
            Gfx.useKey(self.rec)
            love.graphics.setColor(1, 1, 1)
            love.graphics.draw(self.rec.image, q, flip and (baseX + dw) or baseX, groundY + 32 - dh, 0, flip and -s or s, s)
            Gfx.clear()

            love.graphics.setColor(0.7, 0.9, 0.8)
            love.graphics.print(("frame %dx%d  →  tela %dx%d  (escala %.2f)"):format(
                lay.fw, lay.fh, math.floor(dw + 0.5), math.floor(dh + 0.5), lay.scale), bx, by + bh + 6)
            love.graphics.setColor(1, 1, 1)
        else
            love.graphics.setColor(0.6, 0.6, 0.65)
            love.graphics.print("Sem imagem.", bx + 10, by + 10)
            love.graphics.setColor(1, 1, 1)
        end
    end

    -- folha com a grade FIXA; a IMAGEM desliza por baixo (arraste p/ alinhar).
    if self.rec and lay then
        local sx, sy = x1 + 400, self.tab == "frames" and 244 or 398
        local maxW, maxH = w - sx - 30, math.max(180, math.min(self.tab == "frames" and 520 or 282, h - sy - 86))
        local sc = math.min(maxW / self.rec.w, maxH / self.rec.h, 2)
        local dw, dh = self.rec.w * sc, self.rec.h * sc
        local stepx, stepy = (lay.fw + lay.spacingX) * sc, (lay.fh + lay.spacingY) * sc
        self.sheetBox = { x = sx, y = sy, w = dw, h = dh, scale = sc, stepx = stepx, stepy = stepy }

        checker(sx, sy, dw, dh)
        -- imagem deslocada por -offset (recorte global começa em offset)
        love.graphics.setScissor(sx, sy, dw, dh)
        Gfx.useKey(self.rec)
        love.graphics.setColor(1, 1, 1)
        love.graphics.draw(self.rec.image, sx - lay.offsetX * sc, sy - lay.offsetY * sc, 0, sc, sc)
        Gfx.clear()

        -- cada célula no seu recorte REAL = base da grade + ajuste por quadro.
        local cw, ch = lay.fw * sc, lay.fh * sc
        local pcol, prow = Sprite.frameIndex(lay, self.previewDir, self.previewMoving, false, love.timer.getTime())
        local function cellXY(col, row)
            local fo = self.frameOff[Sprite.frameKey(col, row)]
            return sx + col * stepx + (fo and fo.dx or 0) * sc, sy + row * stepy + (fo and fo.dy or 0) * sc
        end
        for row = 0, lay.rows - 1 do
            for col = 0, lay.cols - 1 do
                local cx, cy = cellXY(col, row)
                if col == pcol and row == prow then
                    love.graphics.setColor(0.3, 1, 0.5, 0.16); love.graphics.rectangle("fill", cx, cy, cw, ch)
                end
                local fo = self.frameOff[Sprite.frameKey(col, row)]
                if fo and fo.flipX then
                    love.graphics.setColor(1, 0.4, 1, 0.7)        -- magenta = espelhado
                elseif fo then
                    love.graphics.setColor(0.5, 0.8, 1, 0.6)      -- azul = ajustado
                else
                    love.graphics.setColor(1, 0.9, 0.2, 0.6)      -- amarelo = padrão
                end
                love.graphics.rectangle("line", cx, cy, cw, ch)
            end
        end
        -- quadro selecionado (modo "Quadro"): destaque laranja
        if self.dragTarget == "frame" then
            local cx, cy = cellXY(self.selCol, self.selRow)
            love.graphics.setColor(1, 0.6, 0.1, 1); love.graphics.setLineWidth(2)
            love.graphics.rectangle("line", cx, cy, cw, ch); love.graphics.setLineWidth(1)
        end
        love.graphics.setScissor()
        love.graphics.setColor(self.dragging and 1 or 0.4, 0.7, 1, 0.9); love.graphics.rectangle("line", sx, sy, dw, dh)
        love.graphics.setColor(0.7, 0.8, 0.9)
        local selfo = self.frameOff[Sprite.frameKey(self.selCol, self.selRow)]
        love.graphics.print(("Folha %dx%d  grade %dx%d  frame %dx%d  off %d,%d%s")
            :format(self.rec.w, self.rec.h, lay.cols, lay.rows, lay.fw, lay.fh, lay.offsetX, lay.offsetY,
                self.dragTarget == "frame"
                    and ("   |  quadro (%d,%d): %+d,%+d%s"):format(self.selCol, self.selRow,
                        selfo and selfo.dx or 0, selfo and selfo.dy or 0,
                        (selfo and selfo.flipX) and " espelhado" or "")
                    or ""),
            sx, sy + dh + 6)
        love.graphics.setColor(1, 1, 1)
    end

    -- status
    love.graphics.setColor(0, 0, 0, 0.5); love.graphics.rectangle("fill", 0, h - 28, w, 28)
    love.graphics.setColor(0.7, 1, 0.7); love.graphics.print(self.status, x1, h - 22)
    love.graphics.setColor(0.55, 0.55, 0.7)
    love.graphics.print("INSERT/ESC volta  |  arraste a folha p/ alinhar  |  modo 'Quadro': clique 1 célula e arraste só ela  |  Altura = tamanho no jogo", x1, h - 44)
    love.graphics.setColor(1, 1, 1)
end

return SpriteEditor
