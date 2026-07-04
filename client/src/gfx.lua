-- Carregamento de imagens, reaproveitando assets do client original e aceitando
-- formatos modernos. BMPs usam color-key no pixel (0,0), fiel ao
-- SetMaskColorFromPixel(Surf, 0, 0). PNGs com alpha funcionam sem shader.
-- Compartilhado por tilesets e personagens.

local Gfx = {
    shader = nil,
    cache = {},
    extensions = { ".png", ".bmp", ".jpg", ".jpeg", ".tga", ".dds", ".ktx", ".webp" },
}

local SHADER_CODE = [[
extern vec3 keyColor;
vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
    vec4 p = Texel(tex, tc);
    if (all(lessThanEqual(abs(p.rgb - keyColor), vec3(0.02)))) {
        discard;
    }
    return p * color;
}
]]

function Gfx.init()
    Gfx.shader = love.graphics.newShader(SHADER_CODE)
end

local function extOf(path)
    return (path:match("(%.[^%./\\]+)$") or ""):lower()
end

-- formatos que carregam canal alpha do arquivo
local ALPHA_EXT = { [".png"] = true, [".tga"] = true, [".dds"] = true, [".ktx"] = true, [".webp"] = true }

-- Lê o color type do IHDR de um PNG para saber se ele TEM canal alpha sem varrer
-- a imagem inteira (crucial p/ PNGs grandes, ex. 1254x1254 = ~1.5M pixels).
-- Retorna true (tipos 4/6 = com alpha), false (0/2 = RGB/cinza sem alpha) ou
-- nil (3 = paleta, pode ter tRNS; ou não-PNG) para decidir varrendo.
local function pngAlpha(path)
    local head = love.filesystem.read(path, 26)
    if not head or #head < 26 then return nil end
    if head:byte(1) ~= 0x89 or head:byte(2) ~= 0x50 or head:byte(3) ~= 0x4E or head:byte(4) ~= 0x47 then
        return nil -- sem assinatura PNG
    end
    local ct = head:byte(26) -- color type (offset 25 no arquivo)
    if ct == 4 or ct == 6 then return true end
    if ct == 0 or ct == 2 then return false end
    return nil
end

-- a imagem usa transparência real? (só faz sentido p/ formatos com alpha)
-- Atalho rápido: PNG SEM canal alpha (tipo 0/2 = cinza/RGB) é sempre opaco ->
-- usa color-key do pixel (0,0) sem varrer (rápido p/ PNGs grandes RGB).
-- PNG RGBA/paleta (tipo 4/6/3) PODE estar totalmente opaco com fundo sólido
-- (ex. tilesets), então VARRE com early-exit p/ decidir corretamente: se achar
-- 1 pixel transparente -> usa o alpha; senão -> color-key do (0,0).
local function hasTransparency(path, data, w, h)
    local ext = extOf(path)
    if not ALPHA_EXT[ext] then return false end -- bmp/jpg = sem alpha
    if ext == ".png" and pngAlpha(path) == false then return false end -- RGB/cinza = opaco
    for y = 0, h - 1 do
        for x = 0, w - 1 do
            local _, _, _, a = data:getPixel(x, y)
            if a < 0.99 then return true end
        end
    end
    return false
end

function Gfx.resolve(pathOrStem)
    if love.filesystem.getInfo(pathOrStem) then return pathOrStem end
    if extOf(pathOrStem) ~= "" then return nil end
    for _, ext in ipairs(Gfx.extensions) do
        local path = pathOrStem .. ext
        if love.filesystem.getInfo(path) then return path end
    end
    return nil
end

function Gfx.exists(pathOrStem)
    return Gfx.resolve(pathOrStem) ~= nil
end

function Gfx.invalidate(pathOrStem)
    local path = Gfx.resolve(pathOrStem) or pathOrStem
    if path then Gfx.cache[path] = nil end
end

-- Carrega uma imagem (qualquer formato de Gfx.extensions: .png, .bmp, .jpg...).
-- opts.colorKey:
--   nil/"auto" = PNG/TGA com transparência usam o alpha do arquivo; demais (BMP,
--                JPG, ou PNG sem alpha) usam color-key do pixel (0,0), fiel ao NIP;
--   true       = força color-key (pixel 0,0);
--   false      = nunca usa color-key (respeita o alpha).
-- Retorna { image, w, h, key={r,g,b}|nil, path=... } ou nil.
function Gfx.load(pathOrStem, opts)
    local path = Gfx.resolve(pathOrStem)
    if not path then return nil end
    if Gfx.cache[path] then return Gfx.cache[path] end
    local ok, data = pcall(love.image.newImageData, path)
    if not ok then return nil end
    local img = love.graphics.newImage(data)
    img:setFilter("nearest", "nearest")
    local w, h = img:getWidth(), img:getHeight()

    local colorKey = opts and opts.colorKey
    if colorKey == nil then colorKey = "auto" end
    local key = nil
    if colorKey == true then
        local r, g, b = data:getPixel(0, 0)
        key = { r, g, b }
    elseif colorKey == "auto" and not hasTransparency(path, data, w, h) then
        -- imagem opaca (BMP/JPG ou PNG de fundo sólido): fundo = cor do pixel (0,0)
        local r, g, b = data:getPixel(0, 0)
        key = { r, g, b }
    end
    local rec = { image = img, w = w, h = h, key = key, path = path }
    Gfx.cache[path] = rec
    return rec
end

-- Ativa o shader com o color-key da imagem dada.
function Gfx.useKey(rec)
    if not rec or not rec.key then return end
    love.graphics.setShader(Gfx.shader)
    Gfx.shader:send("keyColor", rec.key)
end

function Gfx.clear()
    love.graphics.setShader()
end

return Gfx
