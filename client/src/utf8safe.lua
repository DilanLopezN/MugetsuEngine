-- Helpers pequenos para evitar strings UTF-8 quebradas nos campos de texto.
-- O erro mais comum aqui e apagar só 1 byte de um caractere com acento.

local ok, mod = pcall(require, "utf8")
local utf8mod = ok and mod or rawget(_G, "utf8")
local U = {}

local function isContinuation(b)
    return b and b >= 0x80 and b <= 0xBF
end

local function validChunk(s)
    if not utf8mod or not utf8mod.len then return true end
    local okLen, len = pcall(utf8mod.len, s)
    return okLen and len ~= nil
end

local function charLenAt(s, i)
    local b = s:byte(i)
    if not b then return nil end
    if b < 0x80 then return 1 end

    local len
    if b >= 0xC2 and b <= 0xDF then
        len = 2
    elseif b >= 0xE0 and b <= 0xEF then
        len = 3
    elseif b >= 0xF0 and b <= 0xF4 then
        len = 4
    else
        return nil
    end

    if i + len - 1 > #s then return nil end
    for j = i + 1, i + len - 1 do
        if not isContinuation(s:byte(j)) then return nil end
    end

    local chunk = s:sub(i, i + len - 1)
    if not validChunk(chunk) then return nil end
    return len
end

function U.clean(s)
    if type(s) ~= "string" then return "" end
    local out, i = {}, 1
    while i <= #s do
        local len = charLenAt(s, i)
        if len then
            out[#out + 1] = s:sub(i, i + len - 1)
            i = i + len
        else
            i = i + 1
        end
    end
    return table.concat(out)
end

function U.backspace(s)
    s = U.clean(s)
    if s == "" then return "" end

    if utf8mod and utf8mod.offset then
        local okOffset, idx = pcall(utf8mod.offset, s, -1)
        if okOffset and idx then
            return s:sub(1, idx - 1)
        end
    end

    local lastStart, i = nil, 1
    while i <= #s do
        local len = charLenAt(s, i)
        if len then
            lastStart = i
            i = i + len
        else
            i = i + 1
        end
    end

    if lastStart then return s:sub(1, lastStart - 1) end
    return ""
end

function U.clampCursor(s, pos)
    s = U.clean(s)
    pos = math.max(0, math.min(tonumber(pos) or #s, #s))
    local last, i = 0, 1
    while i <= #s do
        local len = charLenAt(s, i)
        if not len then break end
        if i - 1 >= pos then return i - 1 end
        last = i + len - 1
        i = i + len
    end
    if pos >= #s then return #s end
    return last
end

function U.prevCursor(s, pos)
    s = U.clean(s)
    pos = U.clampCursor(s, pos)
    if pos <= 0 then return 0 end
    local prev, i = 0, 1
    while i <= #s do
        local len = charLenAt(s, i)
        if not len then break end
        local after = i + len - 1
        if after >= pos then return prev end
        prev = after
        i = i + len
    end
    return prev
end

function U.nextCursor(s, pos)
    s = U.clean(s)
    pos = U.clampCursor(s, pos)
    if pos >= #s then return #s end
    local i = pos + 1
    local len = charLenAt(s, i)
    if len then return math.min(#s, pos + len) end
    return math.min(#s, pos + 1)
end

function U.insertAt(s, pos, t, maxBytes)
    s = U.clean(s)
    t = U.clean(t)
    pos = U.clampCursor(s, pos)
    if maxBytes and #s + #t > maxBytes then
        local room = maxBytes - #s
        if room <= 0 then return s, pos end
        t = U.clean(t:sub(1, room))
    end
    return s:sub(1, pos) .. t .. s:sub(pos + 1), pos + #t
end

function U.deleteBefore(s, pos)
    s = U.clean(s)
    pos = U.clampCursor(s, pos)
    if pos <= 0 then return s, 0 end
    local prev = U.prevCursor(s, pos)
    return s:sub(1, prev) .. s:sub(pos + 1), prev
end

function U.deleteAt(s, pos)
    s = U.clean(s)
    pos = U.clampCursor(s, pos)
    if pos >= #s then return s, pos end
    local nxt = U.nextCursor(s, pos)
    return s:sub(1, pos) .. s:sub(nxt + 1), pos
end

function U.append(s, t, maxBytes)
    s = U.clean(s)
    t = U.clean(t)
    if maxBytes and #s + #t > maxBytes then
        local room = maxBytes - #s
        if room <= 0 then return s end
        return s .. U.clean(t:sub(1, room))
    end
    return s .. t
end

function U.dropFirst(s)
    s = U.clean(s)
    if s == "" then return "" end

    if utf8mod and utf8mod.offset then
        local okOffset, idx = pcall(utf8mod.offset, s, 2)
        if okOffset and idx then return s:sub(idx) end
    end

    local len = charLenAt(s, 1)
    if len then return s:sub(len + 1) end
    return s:sub(2)
end

function U.len(s)
    s = U.clean(s)
    if utf8mod and utf8mod.len then
        local okLen, len = pcall(utf8mod.len, s)
        if okLen and len then return len end
    end
    return #s
end

return U
