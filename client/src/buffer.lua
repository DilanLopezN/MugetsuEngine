-- Buffer de leitura/escrita (espelha clsBuffer.cls / protocol.go).
-- Usa love.data.pack/unpack pois o LuaJIT do LÖVE não tem string.pack.
-- Tudo little-endian; strings = [int32 len][bytes UTF-8].

local Buffer = {}
Buffer.__index = Buffer

function Buffer.new(data)
    return setmetatable({ data = data or "", read = 1 }, Buffer)
end

-- escrita
function Buffer:writeByte(v)
    self.data = self.data .. love.data.pack("string", "<B", v % 256)
end

function Buffer:writeInt16(v)
    self.data = self.data .. love.data.pack("string", "<i2", v)
end

function Buffer:writeInt32(v)
    self.data = self.data .. love.data.pack("string", "<i4", v)
end

function Buffer:writeString(s)
    s = s or ""
    self:writeInt32(#s)
    self.data = self.data .. s
end

-- leitura
function Buffer:readByte()
    local v, np = love.data.unpack("<B", self.data, self.read)
    self.read = np
    return v
end

function Buffer:readInt16()
    local v, np = love.data.unpack("<i2", self.data, self.read)
    self.read = np
    return v
end

function Buffer:readInt32()
    local v, np = love.data.unpack("<i4", self.data, self.read)
    self.read = np
    return v
end

function Buffer:readString()
    local n = self:readInt32()
    if n <= 0 then return "" end
    local s = self.data:sub(self.read, self.read + n - 1)
    self.read = self.read + n
    return s
end

function Buffer:bytes()
    return self.data
end

function Buffer:remaining()
    return #self.data - (self.read - 1)
end

return Buffer
