-- Menu de editores (equivalente ao picAdmin do frmMain). Abre no INSERT.
-- Lista as escolhas de editor; "Map" entra no editor de mapa.

local W = require("src.widgets")
local Sprite = require("src.sprite")

local AdminMenu = {}
AdminMenu.__index = AdminMenu

-- editores do Eclipse (picAdmin): Map, Item, NPC, Spell, Shop, Resource, Animation
local EDITORS = {
    { id = "map", label = "Mapa" },
    { id = "item", label = "Item" },
    { id = "npc", label = "NPC" },
    { id = "spell", label = "Técnica Inata" },
    { id = "shop", label = "Loja" },
    { id = "resource", label = "Recurso" },
    { id = "craftedit", label = "Craft (receitas)" },
    { id = "animation", label = "Animação" },
    { id = "sprite", label = "Sprite (Chara)" },
    { id = "quest", label = "Quest/Missão" },
    { id = "class", label = "Classe" },
    { id = "clan", label = "Clã" },
    { id = "passive", label = "Passivas" },
    { id = "weather", label = "Clima" },
    { id = "aihelp", label = "AI Help" },
}

function AdminMenu.new(onPick, onWarp, onSetSprite, getSprite)
    local self = setmetatable({}, AdminMenu)
    self.onPick = onPick
    self.onWarp = onWarp
    self.onSetSprite = onSetSprite   -- (num) -> troca a sprite do player
    self.getSprite = getSprite       -- () -> sprite atual do player
    self.lastMap = "1"
    self.spriteNum = nil             -- nº digitado na seção de sprite (lembrado)
    self.ui = W.newManager()
    self:build()
    return self
end

function AdminMenu:build()
    local w, h = love.graphics.getDimensions()
    local pw, bh, gap = 320, 40, 10
    local n = #EDITORS
    local warpH = 86  -- espaço da seção de teleporte (título + campo/botão)
    local spriteH = 104 -- espaço da seção de troca de sprite (título + controles + preview)
    local ph = 60 + n * (bh + gap) + warpH + spriteH + 20
    self.x = math.floor((w - pw) / 2)
    self.y = math.floor((h - ph) / 2)
    self.w, self.h = pw, ph

    self.ui = W.newManager()
    local bx = self.x + 20
    local by = self.y + 56
    for _, e in ipairs(EDITORS) do
        local id = e.id
        self.ui:button(bx, by, pw - 40, bh, e.label, function()
            self.onPick(id)
        end)
        by = by + bh + gap
    end
    -- seção: teleportar para qualquer mapa
    self.warpTitleY = by + 6
    local fy = by + 44
    self.fMap = self.ui:field(bx, fy, 120, 32, "Mapa", self.lastMap or "1", true)
    self.ui:button(bx + 132, fy, pw - 40 - 132, 32, "Teleportar", function()
        self:doWarp()
    end)

    -- seção: trocar a sprite do próprio player (com preview ao lado)
    local sy = by + warpH
    self.spriteTitleY = sy
    local rowY = sy + 28
    local cur = self.spriteNum or (self.getSprite and self.getSprite()) or 1
    self.fSprite = self.ui:field(bx, rowY, 54, 30, nil, cur, true)
    self.ui:button(bx + 60, rowY, 28, 30, "<", function() self:stepSprite(-1) end)
    self.ui:button(bx + 92, rowY, 28, 30, ">", function() self:stepSprite(1) end)
    self.ui:button(bx + 124, rowY, 84, 30, "Aplicar", function() self:doSetSprite() end)
    -- caixa de preview (desenhada em draw)
    self.spriteBox = { x = bx + 214, y = sy, w = 66, h = 88 }
end

function AdminMenu:doWarp()
    local num = math.floor(tonumber(self.fMap.value) or 0)
    if num >= 1 and self.onWarp then
        self.lastMap = tostring(num)
        self.onWarp(num)
    end
end

-- incrementa/decrementa o nº de sprite no campo (atualiza o preview)
function AdminMenu:stepSprite(d)
    local n = math.max(1, W.num(self.fSprite, 1) + d)
    self.fSprite.value = tostring(n)
    self.spriteNum = n
end

function AdminMenu:doSetSprite()
    local num = math.max(1, W.num(self.fSprite, 1))
    self.spriteNum = num
    if self.onSetSprite then self.onSetSprite(num) end
end

-- chamado ao abrir o menu: sincroniza o campo com a sprite atual do player
function AdminMenu:onOpen()
    self.spriteNum = (self.getSprite and self.getSprite()) or 1
    if self.fSprite then self.fSprite.value = tostring(self.spriteNum) end
end

function AdminMenu:resize()
    self:build()
end

function AdminMenu:mousepressed(mx, my, button)
    -- clique fora do painel fecha (tratado no main via tecla); aqui só repassa
    self.ui:mousepressed(mx, my, button)
end

function AdminMenu:textinput(t)
    self.ui:textinput(t)
end

-- retorna true se consumiu a tecla (ex.: editando o campo de mapa)
function AdminMenu:keypressed(key)
    if key == "return" or key == "kpenter" then
        if self.ui.focus == self.fMap then self:doWarp(); return true end
        if self.ui.focus == self.fSprite then self:doSetSprite(); return true end
    end
    return self.ui:keypressed(key)
end

function AdminMenu:draw()
    local w, h = love.graphics.getDimensions()
    -- escurece o fundo
    love.graphics.setColor(0, 0, 0, 0.55)
    love.graphics.rectangle("fill", 0, 0, w, h)
    -- painel
    love.graphics.setColor(0.12, 0.12, 0.16, 0.98)
    love.graphics.rectangle("fill", self.x, self.y, self.w, self.h, 6, 6)
    love.graphics.setColor(0.3, 0.5, 0.9)
    love.graphics.rectangle("line", self.x, self.y, self.w, self.h, 6, 6)
    love.graphics.setColor(1, 1, 1)
    love.graphics.print("Editores  (INSERT/ESC fecha)", self.x + 20, self.y + 18)
    -- separador + título da seção de teleporte
    if self.warpTitleY then
        love.graphics.setColor(0.3, 0.5, 0.9, 0.5)
        love.graphics.line(self.x + 16, self.warpTitleY - 4, self.x + self.w - 16, self.warpTitleY - 4)
        love.graphics.setColor(0.85, 0.85, 0.95)
        love.graphics.print("Teleportar para o mapa", self.x + 20, self.warpTitleY)
    end
    -- separador + título + preview da seção de sprite
    if self.spriteTitleY then
        love.graphics.setColor(0.3, 0.5, 0.9, 0.5)
        love.graphics.line(self.x + 16, self.spriteTitleY - 8, self.x + self.w - 16, self.spriteTitleY - 8)
        love.graphics.setColor(0.85, 0.85, 0.95)
        love.graphics.print("Trocar minha sprite (nº)", self.x + 20, self.spriteTitleY)
        self:drawSpritePreview()
    end
    self.ui:draw()
    love.graphics.setColor(1, 1, 1)
end

-- preview do sprite digitado, dentro da caixa (com fit + recorte)
function AdminMenu:drawSpritePreview()
    local box = self.spriteBox
    if not box then return end
    love.graphics.setColor(0.06, 0.06, 0.09)
    love.graphics.rectangle("fill", box.x, box.y, box.w, box.h)
    love.graphics.setColor(0.3, 0.5, 0.9, 0.8)
    love.graphics.rectangle("line", box.x, box.y, box.w, box.h)
    local num = self.fSprite and W.num(self.fSprite, 1) or 1
    local rec = Sprite.load(num)
    if rec then
        local layout = Sprite.layout(rec, num)
        if layout then
            local dw, dh = layout.fw * layout.scale, layout.fh * layout.scale
            local zoom = math.min((box.w - 8) / dw, (box.h - 8) / dh, 3)
            local fw, fh = dw * zoom, dh * zoom
            local px = box.x + (box.w - fw) / 2
            local py = box.y + (box.h - fh) / 2
            love.graphics.setScissor(box.x + 1, box.y + 1, box.w - 2, box.h - 2)
            love.graphics.setColor(1, 1, 1)
            Sprite.drawPreview(num, px, py, zoom, Sprite.DIR.DOWN, false, 0)
            love.graphics.setScissor()
        end
    else
        love.graphics.setColor(0.6, 0.6, 0.7)
        love.graphics.print("?", box.x + box.w / 2 - 4, box.y + box.h / 2 - 8)
    end
    love.graphics.setColor(1, 1, 1)
end

return AdminMenu
