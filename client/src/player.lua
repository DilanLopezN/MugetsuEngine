-- Player jogável (client-side por enquanto; sync multiplayer vem depois).
-- Movimento por tile com offset suave + animação 4x4, igual ao DrawPlayer original.

local Gfx = require("src.gfx")
local Sprite = require("src.sprite")
local Look = require("src.look")
local MapData = require("src.mapdata")
local ItemDB = require("src.itemdb")

local PAPERDOLL_DIR = "assets/paperdolls/"

local TILE = 32
local WALK_SPEED = 160 -- px/s

-- direções (modConstants): UP=0, DOWN=1, LEFT=2, RIGHT=3
local DIR_UP, DIR_DOWN, DIR_LEFT, DIR_RIGHT = 0, 1, 2, 3
local Player = {}
Player.__index = Player

function Player.new(sprite, name)
    return setmetatable({
        x = 5, y = 5, dir = DIR_DOWN,
        xOffset = 0, yOffset = 0,
        moving = false,
        animTime = 0,
        sprite = sprite or 1,
        name = name,
        attackUntil = 0,
        hp = nil, maxHp = nil, -- p/ barra de HP (npcs/outros players)
    }, Player)
end

function Player:startAttack()
    self.attackUntil = love.timer.getTime() + 0.35
end

-- movimento dirigido pelo servidor (jogadores remotos / correção): recebe a
-- posição ABSOLUTA de destino e anima a partir do tile anterior.
function Player:serverMove(nx, ny, dir)
    self.dir = dir or self.dir
    local dx, dy = nx - self.x, ny - self.y
    if dx == 0 and dy == 0 then self.x, self.y = nx, ny; return end
    if math.abs(dx) > 1 or math.abs(dy) > 1 then
        -- teleporte real: sem animação
        self.x, self.y = nx, ny
        self.xOffset, self.yOffset, self.moving = 0, 0, false
        return
    end
    -- mede o intervalo entre passos do servidor e desliza o tile inteiro nesse
    -- tempo (senão desliza rápido e fica parado = parece teleporte).
    local now = love.timer.getTime()
    local gap = self.lastMoveT and (now - self.lastMoveT) or nil
    self.lastMoveT = now
    if gap and gap >= 0.05 and gap <= 1.5 then
        self.serverStepTime = math.max(0.2, math.min(0.6, gap))
    else
        self.serverStepTime = self.serverStepTime or 0.4
    end
    -- offset ADITIVO: mantém o visual contínuo se um novo passo chega antes do
    -- anterior terminar de deslizar (a animação não "pula").
    self.xOffset = (self.xOffset or 0) - dx * TILE
    self.yOffset = (self.yOffset or 0) - dy * TILE
    self.x, self.y = nx, ny
    self.moving = true
end

-- snap imediato (correção de posição autoritativa)
function Player:setXY(x, y, dir)
    self.x, self.y, self.dir = x, y, dir or self.dir
    self.xOffset, self.yOffset, self.moving = 0, 0, false
end

function Player:rec()
    return Sprite.load(self.sprite)
end

-- bit (dir+1) setado no DirBlock = bloqueado naquela direção (isDirBlocked do Eclipse)
local function dirBlocked(dirBlock, dir)
    local bit = 2 ^ (dir + 1)
    return math.floor((dirBlock or 0) / bit) % 2 == 1
end

-- replica CheckDirection: DirBlock do tile atual + tipo do tile alvo
local function blocked(map, fromX, fromY, dir, tx, ty)
    if tx < 0 or ty < 0 or tx > map.maxX or ty > map.maxY then return true end
    -- bloqueio direcional na aresta de saída do tile atual
    if dirBlocked(map.tiles[fromX][fromY].dirBlock, dir) then return true end
    -- RESOURCE não bloqueia sozinho: a colisão do recurso vem do stamp (resBlocked
    -- no main.lua), igual ao servidor.
    if map.tiles[tx][ty].type == MapData.ATTR.BLOCKED then return true end
    return false
end

-- alvo do passo na direção dada
function Player:targetTile(dir)
    local nx, ny = self.x, self.y
    if dir == DIR_UP then ny = ny - 1
    elseif dir == DIR_DOWN then ny = ny + 1
    elseif dir == DIR_LEFT then nx = nx - 1
    elseif dir == DIR_RIGHT then nx = nx + 1 end
    return nx, ny
end

-- tenta iniciar um passo na direção dada
function Player:tryMove(dir, map)
    self.dir = dir
    if self.moving then return end
    local nx, ny = self:targetTile(dir)

    if blocked(map, self.x, self.y, dir, nx, ny) then return end

    self.x, self.y = nx, ny
    if dir == DIR_UP then self.yOffset = TILE
    elseif dir == DIR_DOWN then self.yOffset = -TILE
    elseif dir == DIR_LEFT then self.xOffset = TILE
    elseif dir == DIR_RIGHT then self.xOffset = -TILE end
    self.moving = true
end

function Player:update(dt, map, inputDir)
    if self.moving then
        -- player local usa WALK_SPEED (predição); entidades do servidor (NPCs e
        -- outros players) deslizam na cadência medida do servidor.
        local speed = self.serverStepTime and (TILE / self.serverStepTime) or WALK_SPEED
        -- aura Mugen: desacelerado pelo servidor (S_SLOWED), anda mais devagar
        if self.slowPct and self.slowPct > 0 then
            speed = speed * 100 / (100 + self.slowPct)
        end
        local step = speed * dt
        if self.xOffset > 0 then self.xOffset = math.max(0, self.xOffset - step) end
        if self.xOffset < 0 then self.xOffset = math.min(0, self.xOffset + step) end
        if self.yOffset > 0 then self.yOffset = math.max(0, self.yOffset - step) end
        if self.yOffset < 0 then self.yOffset = math.min(0, self.yOffset + step) end
        if self.xOffset == 0 and self.yOffset == 0 then
            self.moving = false -- pode reativar logo abaixo (andar contínuo)
        end
    end
    -- movimento contínuo enquanto segura a tecla
    if not self.moving and inputDir ~= nil then
        self:tryMove(inputDir, map)
    end
    -- relógio de animação CONTÍNUO: cresce enquanto anda e NÃO reseta no curto
    -- intervalo entre tiles (NPCs/players remotos param 1 frame entre passos do
    -- servidor; sem isso a caminhada reinicia toda hora e parece travada). Só
    -- zera quando fica parado além da janela (animHold).
    if self.moving then
        self.animTime = (self.animTime or 0) + dt
        self.animHold = 0.35
    else
        self.animHold = (self.animHold or 0) - dt
        if self.animHold > 0 then
            self.animTime = (self.animTime or 0) + dt -- segue progredindo no gap
        else
            self.animTime = 0
        end
    end
end

-- posição em pixels do mundo (centro do tile do pé)
function Player:pixelX() return self.x * TILE + self.xOffset + TILE / 2 end
function Player:pixelY() return self.y * TILE + self.yOffset + TILE / 2 end

function Player:draw()
    -- aparência composta (criação de personagem): a base tingida + camadas
    -- assumem o lugar da sheet numérica enquanto o sprite é o "não transformado"
    local lk = Look.active(self)
    local rec = lk and Look.sheet("base", lk.base) or self:rec()
    if not rec then
        -- fallback: quadrado
        love.graphics.setColor(0.2, 0.8, 1)
        love.graphics.rectangle("fill", self.x * TILE + self.xOffset + 6,
            self.y * TILE + self.yOffset + 6, 20, 26)
        love.graphics.setColor(1, 1, 1)
        return
    end
    local attacking = love.timer.getTime() < (self.attackUntil or 0)
    local quad, layout, col, row = Sprite.quad(rec, self.dir, self.moving, attacking,
        self.animTime, lk and nil or self.sprite)
    if not quad then return end
    local scale = layout.scale
    -- âncora: centrado no tile, pés no fundo do tile (vale p/ qualquer tamanho)
    local footX = self.x * TILE + self.xOffset + TILE / 2
    local footYb = self.y * TILE + self.yOffset + TILE
    local dw, dh = layout.fw * scale, layout.fh * scale
    local px = footX - dw / 2
    local py = footYb - dh
    -- espelhamento horizontal por quadro (sx negativo desenha a partir da direita)
    local flip = Sprite.frameFlipX(layout, col, row)
    local sx = flip and -scale or scale
    local drawX = flip and (px + dw) or px

    -- indicador de desaceleração (aura Mugen): anel azulado pulsante sob os pés
    if self.slowPct and self.slowPct > 0 then
        local pulse = 0.5 + 0.5 * math.sin(love.timer.getTime() * 6)
        love.graphics.setLineWidth(2)
        love.graphics.setColor(0.3, 0.55, 1, 0.3 + 0.4 * pulse)
        love.graphics.ellipse("line", footX, footYb - 3, 15 + pulse * 3, 7 + pulse * 1.5)
        love.graphics.setColor(0.55, 0.75, 1, 0.5)
        love.graphics.ellipse("fill", footX, footYb - 3, 15 + pulse * 3, 7 + pulse * 1.5)
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.setLineWidth(1)
    end

    if lk then
        Look.drawFrame(lk, col, row, scale, footX, footYb, flip)
    else
        Gfx.useKey(rec)
        love.graphics.draw(rec.image, quad, drawX, py, 0, sx, scale)
        Gfx.clear()
    end

    -- paperdoll: equipamento por cima, no MESMO frame/direção e na MESMA escala
    -- do personagem (pra alinhar), recortado no grid próprio do paperdoll.
    if self.equip then
        for _, num in ipairs(self.equip) do
            local def = num and num > 0 and ItemDB.get(num) or nil
            local pd = def and def.paperdoll or 0
            if pd and pd > 0 then
                local prec = Gfx.load(PAPERDOLL_DIR .. pd)
                if prec then
                    local plyt = Sprite.layout(prec)
                    local pcol = math.min(col, plyt.cols - 1)
                    local prow = math.min(row, plyt.rows - 1)
                    local pq = Sprite.quadOf(prec, plyt, pcol, prow)
                    local pdw, pdh = plyt.fw * scale, plyt.fh * scale
                    local ppx = footX - pdw / 2
                    Gfx.useKey(prec)
                    love.graphics.draw(prec.image, pq, flip and (ppx + pdw) or ppx, footYb - pdh, 0, sx, scale)
                    Gfx.clear()
                end
            end
        end
    end

    local cx = footX

    -- barra de HP (npcs / outros players com dano)
    if self.maxHp and self.maxHp > 0 and self.hp and self.hp < self.maxHp then
        local bw, bh = 30, 4
        local frac = math.max(0, math.min(1, self.hp / self.maxHp))
        local bx, by = cx - bw / 2, py - 8
        love.graphics.setColor(0, 0, 0, 0.7)
        love.graphics.rectangle("fill", bx - 1, by - 1, bw + 2, bh + 2)
        love.graphics.setColor(0.8, 0.1, 0.1)
        love.graphics.rectangle("fill", bx, by, bw, bh)
        love.graphics.setColor(0.2, 0.9, 0.2)
        love.graphics.rectangle("fill", bx, by, bw * frac, bh)
        love.graphics.setColor(1, 1, 1, 1)
    end

    -- nome acima do personagem
    if self.name and self.name ~= "" then
        local font = love.graphics.getFont()
        local tw = font:getWidth(self.name)
        local nx = cx - tw / 2
        local ny = py - 22
        love.graphics.setColor(0, 0, 0, 0.7)
        love.graphics.print(self.name, nx + 1, ny + 1)
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.print(self.name, nx, ny)
    end
end

-- chave de profundidade (pés) p/ ordenação por Y
function Player:depth()
    return self.y * TILE + self.yOffset
end

Player.DIR = { UP = DIR_UP, DOWN = DIR_DOWN, LEFT = DIR_LEFT, RIGHT = DIR_RIGHT }
return Player
