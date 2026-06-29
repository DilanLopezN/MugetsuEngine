-- Camada de rede TCP (espelha modClientTCP.bas).
-- LÖVE embute o LuaSocket; usamos socket não-bloqueante e desenquadramos
-- [uint32 len][mensagem] manualmente, igual ao IncomingData original.

local socket = require("socket")
local Buffer = require("src.buffer")

local Net = {
    sock = nil,
    connected = false,
    inbuf = "",          -- bytes recebidos ainda não processados
    onMessage = nil,     -- callback(id, buffer)
    host = "127.0.0.1",
    port = 7777,
}

function Net.connect(host, port)
    Net.host = host or Net.host
    Net.port = port or Net.port
    local s, err = socket.tcp()
    if not s then return false, err end
    s:settimeout(2) -- bloqueia até 2s só no connect
    local ok, cerr = s:connect(Net.host, Net.port)
    if not ok then
        s:close()
        return false, cerr
    end
    s:settimeout(0) -- não-bloqueante daqui em diante
    s:setoption("tcp-nodelay", true)
    Net.sock = s
    Net.connected = true
    Net.inbuf = ""
    return true
end

-- envia uma mensagem (Buffer já contendo [id][payload]).
function Net.send(buf)
    if not Net.connected then return end
    local msg = buf:bytes()
    local hdr = love.data.pack("string", "<I4", #msg)
    local data = hdr .. msg
    local i = 1
    while i <= #data do
        local sent, err, last = Net.sock:send(data, i)
        if sent then
            i = sent + 1
        elseif err == "timeout" then
            i = (last or i - 1) + 1 -- continua de onde parou
        else
            Net.disconnect()
            return
        end
    end
end

-- deve ser chamado todo frame: lê o que chegou e despacha mensagens completas.
function Net.update()
    if not Net.connected then return end
    -- drena tudo que estiver disponível
    while true do
        local chunk, err, partial = Net.sock:receive(4096)
        local got = chunk or partial
        if got and #got > 0 then
            Net.inbuf = Net.inbuf .. got
        end
        if err == "closed" then
            Net.disconnect()
            return
        end
        if not chunk then break end -- timeout/sem mais dados agora
    end

    -- desenquadra mensagens completas
    while #Net.inbuf >= 4 do
        local len = love.data.unpack("<I4", Net.inbuf, 1)
        if #Net.inbuf < 4 + len then break end
        local msg = Net.inbuf:sub(5, 4 + len)
        Net.inbuf = Net.inbuf:sub(5 + len)
        local b = Buffer.new(msg)
        local id = b:readInt32()
        if Net.onMessage then Net.onMessage(id, b) end
    end
end

function Net.disconnect()
    if Net.sock then Net.sock:close() end
    Net.sock = nil
    Net.connected = false
end

return Net
