-- Registry central dos elementos editaveis por tela.
-- Nao desenha nada; so padroniza IDs para o editor visual e layouts.

local Registry = { screens = {} }

local function cloneList(list)
    local out = {}
    for i, v in ipairs(list or {}) do out[i] = v end
    return out
end

function Registry.register(screenId, elements)
    if not screenId or screenId == "" then return end
    Registry.screens[screenId] = cloneList(elements)
end

function Registry.add(screenId, elementId)
    if not screenId or not elementId then return end
    local list = Registry.screens[screenId]
    if not list then
        list = {}
        Registry.screens[screenId] = list
    end
    for _, id in ipairs(list) do
        if id == elementId then return end
    end
    list[#list + 1] = elementId
end

function Registry.elements(screenId)
    return cloneList(Registry.screens[screenId] or {})
end

function Registry.all()
    local out = {}
    for screenId, list in pairs(Registry.screens) do
        out[screenId] = cloneList(list)
    end
    return out
end

Registry.register("hud", {
    "hud.hp_bar",
    "hud.ea_bar",
    "hud.ear_bar",
    "hud.exp_bar",
    "hud.hotbar",
    "hud.cast_bar",
    "hud.target",
    "hud.status_line",
})

Registry.register("inventory", {
    "inventory.window",
    "inventory.title",
    "inventory.slots",
})

Registry.register("playerpanel", {
    "playerpanel.window",
    "playerpanel.status",
    "playerpanel.equipment",
    "playerpanel.inventory",
    "playerpanel.hotbar",
})

Registry.register("shop", {
    "shop.window",
    "shop.buy_list",
    "shop.inventory",
})

Registry.register("bank", {
    "bank.window",
    "bank.slots",
})

Registry.register("trade", {
    "trade.window",
    "trade.mine",
    "trade.theirs",
})

return Registry
