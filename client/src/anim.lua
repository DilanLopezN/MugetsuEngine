-- Catálogo de animações + render. Cada AnimationDef tem 2 camadas; cada camada
-- referencia um spritesheet (assets/animations/N.png ou .bmp) com `frames` quadros em
-- fileira, tocados a `loopTime` ms por quadro, `loopCount` vezes.
-- Recorte fiel ao Eclipse: frameWidth = imgWidth / frameCount, frameHeight = imgHeight.
-- Camada 1 (índice 0 no servidor) desenha ABAIXO do player; camada 2 (índice 1) ACIMA.

local Gfx = require("src.gfx")

local Anim = { defs = {}, dir = "assets/animations/" }
local quadCache = {}

function Anim.setDefs(list) Anim.defs = list end
function Anim.get(num) return Anim.defs[num] end

local function defScale(d)
    local scale = tonumber(d and d.scale) or 100
    if scale <= 0 then scale = 100 end
    if scale < 10 then scale = 10 end
    if scale > 500 then scale = 500 end
    return scale / 100
end

-- chave do ajuste por quadro (camada 1-based, frame 0-based)
function Anim.frameKey(layer, frame) return layer .. ":" .. frame end

function Anim.name(num)
    if not num or num <= 0 then return "Nenhuma" end
    local d = Anim.defs[num]
    if d and d.name ~= "" then return d.name end
    return "Anim " .. num
end

function Anim.sheet(sprite)
    if not sprite or sprite <= 0 then return nil end
    return Gfx.load(Anim.dir .. sprite)
end

-- desenha o quadro atual da camada (1 ou 2) de um def, centrado em (cx,cy).
function Anim.drawLayer(d, layer, cx, cy, t, scale)
    if not d then return false end
    local sprite = (d.sprite and d.sprite[layer]) or 0
    local frames = math.max(1, (d.frames and d.frames[layer]) or 1)
    local rec = Anim.sheet(sprite)
    if not rec then return false end
    scale = (scale or 1) * defScale(d)
    -- recorte com margem (offset) e espaço entre quadros (igual ao editor de sprite)
    local offX = (d.offsetX and d.offsetX[layer]) or 0
    local offY = (d.offsetY and d.offsetY[layer]) or 0
    local spacing = (d.spacing and d.spacing[layer]) or 0
    local fw = math.max(1, math.floor((rec.w - offX - (frames - 1) * spacing) / frames))
    local fh = math.max(1, rec.h - offY)
    local loopTime = math.max(0.01, ((d.loopTime and d.loopTime[layer]) or 100) / 1000)
    local f = math.floor((t or 0) / loopTime) % frames
    -- trava num frame específico após X ms (HoldMs>0)
    local holdMs = (d.holdMs and d.holdMs[layer]) or 0
    if holdMs > 0 and (t or 0) * 1000 >= holdMs then
        local hf = (d.holdFrame and d.holdFrame[layer]) or 0
        f = math.max(0, math.min(hf, frames - 1))
    end
    -- ajuste fino por quadro (reposicionar 1 frame)
    local fdx, fdy = 0, 0
    if d.frameOff then
        local fo = d.frameOff[Anim.frameKey(layer, f)]
        if fo then fdx, fdy = fo.dx or 0, fo.dy or 0 end
    end
    local fx = offX + f * (fw + spacing) + fdx
    local fy = offY + fdy
    local key = sprite .. "_" .. frames .. "_" .. f .. "_" .. offX .. "_" .. offY .. "_" .. spacing .. "_" .. fdx .. "_" .. fdy
    local q = quadCache[key]
    if not q then q = love.graphics.newQuad(fx, fy, fw, fh, rec.w, rec.h); quadCache[key] = q end
    Gfx.useKey(rec)
    love.graphics.setColor(1, 1, 1)
    love.graphics.draw(rec.image, q, cx - fw * scale / 2, cy - fh * scale / 2, 0, scale, scale)
    Gfx.clear()
    return true
end

-- desenha as 2 camadas de um def arbitrário (preview do editor).
function Anim.drawDef(d, cx, cy, t, scale)
    if not d then return false end
    local any = Anim.drawLayer(d, 1, cx, cy, t, scale)
    if Anim.drawLayer(d, 2, cx, cy, t, scale) then any = true end
    return any
end

-- desenha as 2 camadas da animação `num` (do catálogo).
function Anim.draw(num, cx, cy, t, scale)
    return Anim.drawDef(Anim.defs[num], cx, cy, t, scale)
end

-- desenha SÓ uma camada da animação do catálogo (p/ separar abaixo/acima do player).
function Anim.drawLayerNum(num, layer, cx, cy, t, scale)
    return Anim.drawLayer(Anim.defs[num], layer, cx, cy, t, scale)
end

-- a animação tem alguma camada com sprite?
function Anim.exists(num)
    local d = Anim.defs[num]
    if not d then return false end
    return ((d.sprite and d.sprite[1]) or 0) > 0 or ((d.sprite and d.sprite[2]) or 0) > 0
end

-- tira de frames: desenha o spritesheet escalado em (x,y) dentro de maxW x maxH,
-- com os RETÂNGULOS reais de cada quadro (considerando offset/spacing) p/ ajustar
-- o recorte. Retorna largura/altura reais do sprite + escala (x,y,sc) ou nil.
-- frameOff = lookup do quadro (frame int -> {dx,dy}) p/ esta camada; sel = frame
-- selecionado (ou nil) p/ destacar.
function Anim.drawSheet(sprite, x, y, maxW, maxH, frames, offX, offY, spacing, frameOff, sel)
    local rec = Anim.sheet(sprite)
    if not rec then return nil end
    local sc = math.min(maxW / rec.w, maxH / rec.h, 4)
    local dw, dh = rec.w * sc, rec.h * sc
    Gfx.useKey(rec)
    love.graphics.setColor(1, 1, 1)
    love.graphics.draw(rec.image, x, y, 0, sc, sc)
    Gfx.clear()
    frames = math.max(1, frames or 1)
    offX, offY, spacing = offX or 0, offY or 0, spacing or 0
    local fw = math.max(1, math.floor((rec.w - offX - (frames - 1) * spacing) / frames))
    local fh = math.max(1, rec.h - offY)
    -- retângulo de cada quadro (com ajuste por frame) na escala da tira
    for i = 0, frames - 1 do
        local fo = frameOff and frameOff[i]
        local fdx = (fo and fo.dx or 0)
        local fdy = (fo and fo.dy or 0)
        local fx = (offX + i * (fw + spacing) + fdx) * sc
        local fyr = (offY + fdy) * sc
        if i == sel then
            love.graphics.setColor(1, 0.6, 0.1, 0.9); love.graphics.setLineWidth(2)
        elseif fo then
            love.graphics.setColor(0.5, 0.9, 1, 0.85); love.graphics.setLineWidth(1)
        else
            love.graphics.setColor(1, 0.9, 0.2, 0.8); love.graphics.setLineWidth(1)
        end
        love.graphics.rectangle("line", x + fx, y + fyr, fw * sc, fh * sc)
    end
    love.graphics.setLineWidth(1)
    love.graphics.setColor(0.4, 0.7, 1, 0.5)
    love.graphics.rectangle("line", x, y, dw, dh)
    love.graphics.setColor(1, 1, 1)
    return rec.w, rec.h, dw, dh, sc
end

-- duração total (s) da animação (maior camada), p/ saber quando o efeito termina.
function Anim.duration(num)
    local d = Anim.defs[num]
    if not d then return 0 end
    local best = 0
    for layer = 1, 2 do
        local frames = math.max(1, (d.frames and d.frames[layer]) or 1)
        local loops = math.max(1, (d.loopCount and d.loopCount[layer]) or 1)
        local lt = ((d.loopTime and d.loopTime[layer]) or 100) / 1000
        local total = frames * loops * lt
        if ((d.sprite and d.sprite[layer]) or 0) > 0 and total > best then best = total end
    end
    return best
end

return Anim
