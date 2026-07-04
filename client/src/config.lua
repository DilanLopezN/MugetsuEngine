-- Configuração de conexão + assets externos (build distribuída).
--
-- HOST/PORTA do servidor, em ordem de prioridade:
--   1. server.cfg ao lado do executável (ou na raiz do repo, em dev):
--        host=play.seujogo.com
--        port=7777
--   2. Env MUGETSU_HOST / MUGETSU_PORT (dev).
--   3. Default embutido (127.0.0.1:7777).
--
-- ASSETS EXTERNOS: se existir uma pasta `game-assets/` ao lado do executável,
-- ela é montada como "assets" — o código carrega `assets/...` igual, mas do
-- diretório externo (permite distribuir código pequeno + assets à parte).

local Config = { host = "127.0.0.1", port = 7777 }

local function parseCfg(text)
    for line in (text or ""):gmatch("[^\r\n]+") do
        local k, v = line:match("^%s*([%w_]+)%s*=%s*(%S+)")
        if k == "host" then Config.host = v
        elseif k == "port" then Config.port = tonumber(v) or Config.port end
    end
end

function Config.init()
    -- monta o diretório que contém o executável/.love (ou a raiz do repo em dev)
    local base = love.filesystem.getSourceBaseDirectory()
    if base and base ~= "" then
        pcall(love.filesystem.mount, base, "extern")
        -- assets externos (build distribuída: game-assets/ ao lado do exe)
        if love.filesystem.getInfo("extern/game-assets") then
            pcall(love.filesystem.mount, base .. "/game-assets", "assets")
        end
    end
    -- server.cfg: ao lado do exe > no save dir do LÖVE
    local cfg = love.filesystem.read("extern/server.cfg") or love.filesystem.read("server.cfg")
    if cfg then parseCfg(cfg) end
    -- env sobrescreve o arquivo (conveniência de dev)
    local eh, ep = os.getenv("MUGETSU_HOST"), os.getenv("MUGETSU_PORT")
    if eh and eh ~= "" then Config.host = eh end
    if ep and tonumber(ep) then Config.port = tonumber(ep) end
    return Config
end

return Config
