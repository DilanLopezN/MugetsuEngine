-- Fundo de mapa: um PNG de alta qualidade desenhado ATRÁS de todos os tiles,
-- esticado para cobrir o mapa inteiro. Os arquivos ficam em assets/backgrounds
-- e o nome é definido nas Propriedades do Mapa (com ou sem extensão).

local TILE = 32

local Backgrounds = {}
local cache = {} -- [nome] = Image | false (false = tentou e não achou)

local function load(name)
    if cache[name] ~= nil then return cache[name] or nil end
    local tries = { name }
    if not name:match("%.%w+$") then -- sem extensão: tenta .png e .jpg
        tries = { name .. ".png", name .. ".jpg", name }
    end
    for _, fn in ipairs(tries) do
        local ok, img = pcall(love.graphics.newImage, "assets/backgrounds/" .. fn)
        if ok and img then
            img:setFilter("linear", "linear") -- suaviza o resize do PNG grande
            cache[name] = img
            return img
        end
    end
    cache[name] = false
    return nil
end

-- desenha o fundo do mapa (coordenadas de mundo; chamar depois do camera:apply)
function Backgrounds.draw(map)
    local name = map and map.background
    if not name or name == "" then return end
    local img = load(name)
    if not img then return end
    local mw = (map.maxX + 1) * TILE
    local mh = (map.maxY + 1) * TILE
    love.graphics.setColor(1, 1, 1)
    love.graphics.draw(img, 0, 0, 0, mw / img:getWidth(), mh / img:getHeight())
end

-- limpa o cache (ex.: p/ recarregar um PNG substituído sem reabrir o jogo)
function Backgrounds.reload()
    cache = {}
end

return Backgrounds
