-- Buffer de leitura/escrita (espelha clsBuffer.cls / protocol.go).
-- Usa love.data.pack/unpack pois o LuaJIT do LÖVE não tem string.pack.
-- Tudo little-endian; strings = [int32 len][bytes UTF-8].

local Buffer = {}
Buffer.__index = Buffer

function Buffer.new(data)
    return setmetatable({ data = data or "", parts = data and nil or {}, read = 1 }, Buffer)
end

local function append(self, chunk)
    if self.parts then
        self.parts[#self.parts + 1] = chunk
    else
        self.data = self.data .. chunk
    end
end

-- escrita
function Buffer:writeByte(v)
    append(self, love.data.pack("string", "<B", v % 256))
end

function Buffer:writeInt16(v)
    append(self, love.data.pack("string", "<i2", v))
end

function Buffer:writeInt32(v)
    append(self, love.data.pack("string", "<i4", v))
end

function Buffer:writeString(s)
    s = s or ""
    self:writeInt32(#s)
    append(self, s)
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
    if self.parts then
        self.data = table.concat(self.parts)
        self.parts = nil
    end
    return self.data
end

function Buffer:remaining()
    return #self.data - (self.read - 1)
end

return Buffer
