local Passive = {
    defs = {},
    points = 0,
    allocs = {},
}

Passive.KINDS = {
    [0] = "Nenhum",
    [1] = "EA máxima +%",
    [2] = "HP máximo +%",
    [3] = "Cooldown spell -%",
    [4] = "Custo EA -%",
}

function Passive.readDef(b)
    return {
        num = b:readInt32(),
        name = b:readString(),
        desc = b:readString(),
        kind = b:readByte(),
        valuePct = b:readInt32(),
        maxRank = b:readInt32(),
        spellScoped = b:readByte(),
    }
end

function Passive.writeDef(b, d)
    b:writeInt32(d.num or 0)
    b:writeString(d.name or "")
    b:writeString(d.desc or "")
    b:writeByte(d.kind or 0)
    b:writeInt32(d.valuePct or 0)
    b:writeInt32(d.maxRank or 1)
    b:writeByte(d.spellScoped or 0)
end

function Passive.setDefs(defs)
    Passive.defs = defs or {}
end

function Passive.setState(points, allocs)
    Passive.points = points or 0
    Passive.allocs = allocs or {}
end

function Passive.rank(num, spellNum)
    spellNum = spellNum or 0
    for _, a in ipairs(Passive.allocs) do
        if a.num == num and (a.spellNum or 0) == spellNum then return a.rank or 0 end
    end
    return 0
end

return Passive
