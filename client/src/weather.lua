-- Clima visual por mapa. O valor vem de map.weather:
-- 0 limpo, 1 chuva, 2 neve, 3 neblina, 4 tempestade, 5 cinzas, 6 pétalas,
-- 7 nuvens, 8 pássaros.
--
-- TUDO AQUI É PROCEDURAL (desenhado por código, sem assets). Para criar uma
-- VARIAÇÃO nova: (1) adicione a constante e o `defs[N] = {label, count}`;
-- (2) suba Weather.MAX; (3) dê os atributos da partícula em makeParticle;
-- (4) trate o movimento no Weather.update; (5) desenhe no Weather.draw
-- (tinta de tela + partículas). O editor de mapa cicla os tipos sozinho pelo
-- botão "Clima" (usa Weather.next/name) — nada mais a mexer.

local Weather = {}

Weather.NONE = 0
Weather.RAIN = 1
Weather.SNOW = 2
Weather.FOG = 3
Weather.STORM = 4
Weather.ASH = 5
Weather.PETAL = 6 -- exemplo de variação: pétalas de sakura ao vento
Weather.CLOUDS = 7
Weather.BIRDS = 8
Weather.MAX = 8

local defs = {
    [Weather.NONE] = { label = "Limpo", count = 0 },
    [Weather.RAIN] = { label = "Chuva", count = 190 },
    [Weather.SNOW] = { label = "Neve", count = 120 },
    [Weather.FOG] = { label = "Neblina", count = 24 },
    [Weather.STORM] = { label = "Tempestade", count = 260 },
    [Weather.ASH] = { label = "Cinzas", count = 95 },
    [Weather.PETAL] = { label = "Pétalas", count = 70 },
    [Weather.CLOUDS] = { label = "Nuvens", count = 10 },
    [Weather.BIRDS] = { label = "Pássaros", count = 8 },
}

local state = {
    kind = -1,
    particles = {},
    fog = {},
    clouds = {},
    birds = {},
    lightning = 0,
    nextFlash = 2,
    time = 0,
}
local areaStates = {}

-- ---- climas CUSTOMIZADOS (catálogo do editor de Clima, S_WEATHER_DEFS) ----
-- Um mapa com weather = 100+num usa a definição customizada `num`. Os campos
-- da def parametrizam o mesmo sistema de partículas dos climas embutidos.

Weather.KIND_BASE = 100 -- weather do mapa = KIND_BASE + num da def customizada
local customs = {}      -- [num] = def (só as com nome)

function Weather.setDefs(list)
    customs = {}
    for _, d in ipairs(list or {}) do
        if d.name and d.name ~= "" then customs[d.num] = d end
    end
end

function Weather.custom(kind)
    if kind >= Weather.KIND_BASE then return customs[kind - Weather.KIND_BASE] end
    return nil
end

-- lista p/ o seletor do mapa: embutidos + customizados (por nome)
function Weather.options()
    local out = {}
    for k = 0, Weather.MAX do out[#out + 1] = { kind = k, name = defs[k].label } end
    local nums = {}
    for n in pairs(customs) do nums[#nums + 1] = n end
    table.sort(nums)
    for _, n in ipairs(nums) do
        out[#out + 1] = { kind = Weather.KIND_BASE + n, name = customs[n].name }
    end
    return out
end

local function normalize(kind)
    kind = math.floor(tonumber(kind) or 0)
    if kind >= Weather.KIND_BASE and customs[kind - Weather.KIND_BASE] then return kind end
    if not defs[kind] then return Weather.NONE end
    return kind
end

function Weather.name(kind)
    kind = math.floor(tonumber(kind) or 0)
    local c = Weather.custom(kind)
    if c then return c.name end
    return defs[kind] and defs[kind].label or ("Clima " .. tostring(kind))
end

function Weather.next(kind, delta)
    kind = normalize(kind)
    if kind >= Weather.KIND_BASE then kind = Weather.NONE end
    delta = delta or 1
    return (kind + delta) % (Weather.MAX + 1)
end

function Weather.normalize(kind)
    return normalize(kind)
end

local function screenSize()
    local w, h = love.graphics.getDimensions()
    return math.max(1, w), math.max(1, h)
end

local function rand(a, b)
    return a + love.math.random() * (b - a)
end

local function makeParticle(kind, w, h, initial)
    local p = {
        x = rand(-80, w + 80),
        y = initial and rand(-80, h + 80) or rand(-120, -10),
    }
    if kind == Weather.RAIN or kind == Weather.STORM then
        p.len = kind == Weather.STORM and rand(16, 30) or rand(12, 24)
        p.speed = kind == Weather.STORM and rand(620, 920) or rand(420, 690)
        p.wind = kind == Weather.STORM and rand(-210, -120) or rand(-130, -70)
        p.alpha = kind == Weather.STORM and rand(0.45, 0.78) or rand(0.35, 0.62)
    elseif kind == Weather.SNOW then
        p.size = rand(1.2, 3.2)
        p.speed = rand(26, 78)
        p.wind = rand(-28, 28)
        p.phase = rand(0, 6.28)
        p.alpha = rand(0.45, 0.85)
    elseif kind == Weather.ASH then
        p.size = rand(1.0, 2.6)
        p.speed = rand(24, 70)
        p.wind = rand(-18, 38)
        p.phase = rand(0, 6.28)
        p.alpha = rand(0.28, 0.58)
    elseif kind == Weather.PETAL then
        p.size = rand(2.2, 4.4)   -- raio maior da pétala (elipse)
        p.speed = rand(18, 46)    -- cai devagar
        p.wind = rand(14, 52)     -- deriva pro lado com o vento
        p.phase = rand(0, 6.28)
        p.spin = rand(1.2, 3.4)   -- rotação da pétala
        p.alpha = rand(0.5, 0.9)
    end
    return p
end

local function makeFog(w, h)
    return {
        x = rand(-w * 0.25, w),
        y = rand(0, h),
        w = rand(w * 0.18, w * 0.45),
        h = rand(34, 95),
        speed = rand(8, 28),
        alpha = rand(0.035, 0.08),
    }
end

local function makeCloud(w, h)
    return {
        x = rand(-w * 0.45, w),
        y = rand(h * 0.04, h * 0.42),
        w = rand(80, 190),
        h = rand(24, 58),
        speed = rand(12, 34),
        alpha = rand(0.16, 0.34),
    }
end

local function makeBird(w, h, initial)
    return {
        x = initial and rand(-w * 0.15, w) or rand(-w * 0.35, -20),
        y = rand(h * 0.08, h * 0.48),
        size = rand(5, 11),
        speed = rand(70, 150),
        phase = rand(0, 6.28),
        alpha = rand(0.48, 0.82),
    }
end

-- ---- simulador de clima CUSTOMIZADO (def do editor) ----
-- Isolado em "sim" para o editor rodar um preview independente do jogo.

local function makeCustomParticle(d, w, h, initial)
    return {
        x = rand(-80, w + 80),
        y = initial and rand(-80, h + 80) or rand(-120, -10),
        len = rand(math.max(1, d.sizeMin or 2), math.max(1, d.sizeMax or 4)),
        speed = rand(d.speedMin or 30, math.max(d.speedMin or 30, d.speedMax or 60)),
        wind = rand(d.windMin or 0, math.max(d.windMin or 0, d.windMax or 0)),
        phase = rand(0, 6.28),
        alpha = rand((d.alphaMin or 40) / 100, math.max(d.alphaMin or 40, d.alphaMax or 80) / 100),
    }
end

function Weather.simNew(d, w, h)
    local sim = { particles = {}, fog = {}, clouds = {}, birds = {}, lightning = 0, nextFlash = rand(2.5, 7), time = 0 }
    local count = math.min(500, math.max(0, d.count or 0))
    for i = 1, count do sim.particles[i] = makeCustomParticle(d, w, h, true) end
    if (d.fog or 0) ~= 0 then
        for i = 1, 18 do sim.fog[i] = makeFog(w, h) end
    end
    if (d.clouds or 0) ~= 0 then
        for i = 1, 8 do sim.clouds[i] = makeCloud(w, h) end
    end
    if (d.birds or 0) ~= 0 then
        for i = 1, 7 do sim.birds[i] = makeBird(w, h, true) end
    end
    return sim
end

function Weather.simUpdate(d, sim, dt, w, h)
    sim.time = sim.time + dt
    if (d.lightning or 0) ~= 0 then
        sim.nextFlash = sim.nextFlash - dt
        if sim.nextFlash <= 0 then
            sim.lightning = rand(0.08, 0.18)
            sim.nextFlash = rand(3.5, 8)
        end
        if sim.lightning > 0 then sim.lightning = math.max(0, sim.lightning - dt) end
    end
    local sway = d.sway or 0
    for _, p in ipairs(sim.particles) do
        p.phase = p.phase + dt * 1.5
        p.x = p.x + (p.wind + math.sin(p.phase) * sway) * dt
        p.y = p.y + p.speed * dt
        if p.y > h + 20 or p.x < -100 or p.x > w + 100 then
            local np = makeCustomParticle(d, w, h, false)
            for k, v in pairs(np) do p[k] = v end
        end
    end
    for _, f in ipairs(sim.fog) do
        f.x = f.x + f.speed * dt
        if f.x > w + f.w then
            f.x = -f.w
            f.y = rand(0, h)
        end
    end
    for _, c in ipairs(sim.clouds) do
        c.x = c.x + c.speed * dt
        if c.x > w + c.w then
            local nc = makeCloud(w, h)
            nc.x = -nc.w
            for k, v in pairs(nc) do c[k] = v end
        end
    end
    for _, bird in ipairs(sim.birds) do
        bird.phase = bird.phase + dt * 8
        bird.x = bird.x + bird.speed * dt
        if bird.x > w + 30 then
            local nb = makeBird(w, h, false)
            for k, v in pairs(nb) do bird[k] = v end
        end
    end
end

local function drawCloud(c, ox, oy, r, g, b)
    r, g, b = r or 0.92, g or 0.96, b or 1.0
    love.graphics.setColor(r, g, b, c.alpha)
    love.graphics.ellipse("fill", ox + c.x, oy + c.y, c.w * 0.42, c.h * 0.55)
    love.graphics.ellipse("fill", ox + c.x - c.w * 0.24, oy + c.y + c.h * 0.06, c.w * 0.32, c.h * 0.42)
    love.graphics.ellipse("fill", ox + c.x + c.w * 0.28, oy + c.y + c.h * 0.04, c.w * 0.34, c.h * 0.40)
end

-- cor das nuvens de uma def customizada (0,0,0 = padrão branco azulado)
local function cloudColor(d)
    local cr, cg, cb = d.cloudR or 0, d.cloudG or 0, d.cloudB or 0
    if cr == 0 and cg == 0 and cb == 0 then return nil end
    return cr / 255, cg / 255, cb / 255
end

local function drawBird(b, ox, oy)
    local flap = math.sin(b.phase or 0) * 0.45
    local s = b.size or 7
    love.graphics.setColor(0.06, 0.065, 0.075, b.alpha)
    love.graphics.setLineWidth(2)
    love.graphics.line(ox + b.x, oy + b.y, ox + b.x - s, oy + b.y + s * (0.45 + flap))
    love.graphics.line(ox + b.x, oy + b.y, ox + b.x + s, oy + b.y + s * (0.45 - flap))
    love.graphics.setLineWidth(1)
end

-- desenha o clima customizado numa área (ox,oy,w,h) — tela cheia no jogo,
-- caixinha no preview do editor
function Weather.simDraw(d, sim, ox, oy, w, h)
    local tr, tg, tb = (d.tintR or 0) / 255, (d.tintG or 0) / 255, (d.tintB or 0) / 255
    if (d.tintA or 0) > 0 then
        love.graphics.setColor(tr, tg, tb, (d.tintA or 0) / 100)
        love.graphics.rectangle("fill", ox, oy, w, h)
    end
    if (d.fog or 0) ~= 0 then
        for _, f in ipairs(sim.fog) do
            love.graphics.setColor(0.78, 0.82, 0.86, f.alpha)
            love.graphics.ellipse("fill", ox + f.x, oy + f.y, f.w, f.h)
        end
    end
    if sim.lightning and sim.lightning > 0 then
        love.graphics.setColor(0.75, 0.86, 1, math.min(0.42, sim.lightning * 3.6))
        love.graphics.rectangle("fill", ox, oy, w, h)
    end
    local ccr, ccg, ccb = cloudColor(d)
    for _, c in ipairs(sim.clouds or {}) do drawCloud(c, ox, oy, ccr, ccg, ccb) end
    for _, b in ipairs(sim.birds or {}) do drawBird(b, ox, oy) end
    local pr, pg, pb = (d.r or 255) / 255, (d.g or 255) / 255, (d.b or 255) / 255
    local shape = d.shape or 1
    love.graphics.setLineWidth(1)
    for _, p in ipairs(sim.particles) do
        love.graphics.setColor(pr, pg, pb, p.alpha)
        if shape == 0 then -- linha (chuva)
            love.graphics.line(ox + p.x, oy + p.y, ox + p.x + p.wind * 0.035, oy + p.y + p.len)
        elseif shape == 2 then -- elipse girando (pétala/folha)
            love.graphics.push()
            love.graphics.translate(ox + p.x, oy + p.y)
            love.graphics.rotate(p.phase * ((d.spin or 20) / 10))
            love.graphics.ellipse("fill", 0, 0, p.len, p.len * 0.45)
            love.graphics.pop()
        else -- círculo (neve/cinzas)
            love.graphics.circle("fill", ox + p.x, oy + p.y, p.len)
        end
    end
    love.graphics.setColor(1, 1, 1, 1)
end

local function reset(kind, st, w, h)
    st = st or state
    if not w or not h then w, h = screenSize() end
    st.kind = kind
    st.time = 0
    st.lightning = 0
    st.nextFlash = rand(2.5, 7)
    st.particles = {}
    st.fog = {}
    st.clouds = {}
    st.birds = {}
    -- clima customizado: instancia o simulador parametrizado da def
    local c = Weather.custom(kind)
    st.customDef, st.customSim = c, nil
    if c then
        st.customSim = Weather.simNew(c, w, h)
        return
    end

    local count = defs[kind] and defs[kind].count or 0
    for i = 1, count do
        if kind ~= Weather.CLOUDS and kind ~= Weather.BIRDS then
            st.particles[i] = makeParticle(kind, w, h, true)
        end
    end
    if kind == Weather.FOG or kind == Weather.STORM then
        local n = kind == Weather.STORM and 10 or 24
        for i = 1, n do st.fog[i] = makeFog(w, h) end
    end
    if kind == Weather.CLOUDS then
        for i = 1, count do st.clouds[i] = makeCloud(w, h) end
    elseif kind == Weather.BIRDS then
        for i = 1, count do st.birds[i] = makeBird(w, h, true) end
    end
end

local function updateState(st, dt, kind, w, h)
    kind = normalize(kind)
    if kind ~= st.kind then reset(kind, st, w, h) end
    st.time = st.time + dt
    if kind == Weather.NONE then return end
    if st.customSim then
        Weather.simUpdate(st.customDef, st.customSim, dt, w, h)
        return
    end

    if kind == Weather.STORM then
        st.nextFlash = st.nextFlash - dt
        if st.nextFlash <= 0 then
            st.lightning = rand(0.08, 0.18)
            st.nextFlash = rand(3.5, 8)
        end
        if st.lightning > 0 then
            st.lightning = math.max(0, st.lightning - dt)
        end
    end

    for _, p in ipairs(st.particles) do
        if kind == Weather.RAIN or kind == Weather.STORM then
            p.x = p.x + p.wind * dt
            p.y = p.y + p.speed * dt
            if p.y > h + p.len or p.x < -120 then
                local np = makeParticle(kind, w, h, false)
                for k, v in pairs(np) do p[k] = v end
            end
        elseif kind == Weather.SNOW or kind == Weather.ASH or kind == Weather.PETAL then
            p.phase = p.phase + dt * (kind == Weather.PETAL and 1.2 or 1.8)
            local sway = kind == Weather.PETAL and 34 or 18 -- pétala balança mais
            p.x = p.x + (p.wind + math.sin(p.phase) * sway) * dt
            p.y = p.y + p.speed * dt
            if p.y > h + 12 or p.x < -80 or p.x > w + 80 then
                local np = makeParticle(kind, w, h, false)
                for k, v in pairs(np) do p[k] = v end
            end
        end
    end

    for _, f in ipairs(st.fog) do
        f.x = f.x + f.speed * dt
        if f.x > w + f.w then
            f.x = -f.w
            f.y = rand(0, h)
            f.speed = rand(8, 28)
        end
    end
    for _, c in ipairs(st.clouds) do
        c.x = c.x + c.speed * dt
        if c.x > w + c.w then
            local nc = makeCloud(w, h)
            nc.x = -nc.w
            for k, v in pairs(nc) do c[k] = v end
        end
    end
    for _, b in ipairs(st.birds) do
        b.phase = b.phase + dt * 8
        b.x = b.x + b.speed * dt
        if b.x > w + 30 then
            local nb = makeBird(w, h, false)
            for k, v in pairs(nb) do b[k] = v end
        end
    end
end

function Weather.update(dt, kind)
    local w, h = screenSize()
    updateState(state, dt, kind, w, h)
end

function Weather.updateArea(dt, kind, key, w, h)
    key = tostring(key or "area")
    local st = areaStates[key]
    if not st then
        st = { kind = -1, particles = {}, fog = {}, clouds = {}, birds = {}, lightning = 0, nextFlash = 2, time = 0 }
        areaStates[key] = st
    end
    updateState(st, dt, kind, math.max(1, w or 1), math.max(1, h or 1))
end

local function drawFog(st, ox, oy, w, h, alphaMul)
    love.graphics.setColor(0.82, 0.86, 0.9, 0.10 * (alphaMul or 1))
    love.graphics.rectangle("fill", ox, oy, w, h)
    for _, f in ipairs(st.fog) do
        love.graphics.setColor(0.78, 0.82, 0.86, f.alpha * (alphaMul or 1))
        love.graphics.ellipse("fill", ox + f.x, oy + f.y, f.w, f.h)
    end
end

local function drawState(st, ox, oy, w, h)
    local kind = st.kind
    if st.customSim then -- clima customizado (editor de Clima)
        Weather.simDraw(st.customDef, st.customSim, ox, oy, w, h)
        return
    end
    if kind == Weather.NONE or not defs[kind] then return end

    if kind == Weather.RAIN then
        love.graphics.setColor(0.04, 0.06, 0.09, 0.12)
        love.graphics.rectangle("fill", ox, oy, w, h)
    elseif kind == Weather.SNOW then
        love.graphics.setColor(0.65, 0.78, 0.92, 0.055)
        love.graphics.rectangle("fill", ox, oy, w, h)
    elseif kind == Weather.FOG then
        drawFog(st, ox, oy, w, h, 1.5)
    elseif kind == Weather.STORM then
        love.graphics.setColor(0.02, 0.025, 0.04, 0.28)
        love.graphics.rectangle("fill", ox, oy, w, h)
        drawFog(st, ox, oy, w, h, 0.75)
        if st.lightning > 0 then
            love.graphics.setColor(0.75, 0.86, 1, math.min(0.42, st.lightning * 3.6))
            love.graphics.rectangle("fill", ox, oy, w, h)
        end
    elseif kind == Weather.ASH then
        love.graphics.setColor(0.16, 0.13, 0.10, 0.13)
        love.graphics.rectangle("fill", ox, oy, w, h)
    elseif kind == Weather.PETAL then
        love.graphics.setColor(1, 0.75, 0.85, 0.04) -- tinta rosada bem leve
        love.graphics.rectangle("fill", ox, oy, w, h)
    end

    for _, c in ipairs(st.clouds or {}) do drawCloud(c, ox, oy) end
    for _, b in ipairs(st.birds or {}) do drawBird(b, ox, oy) end

    love.graphics.setLineWidth(1)
    if kind == Weather.RAIN or kind == Weather.STORM then
        for _, p in ipairs(st.particles) do
            love.graphics.setColor(0.62, 0.76, 0.95, p.alpha)
            love.graphics.line(ox + p.x, oy + p.y, ox + p.x + p.wind * 0.035, oy + p.y + p.len)
        end
    elseif kind == Weather.SNOW then
        for _, p in ipairs(st.particles) do
            love.graphics.setColor(0.95, 0.98, 1, p.alpha)
            love.graphics.circle("fill", ox + p.x, oy + p.y, p.size)
        end
    elseif kind == Weather.ASH then
        for _, p in ipairs(st.particles) do
            love.graphics.setColor(0.86, 0.72, 0.5, p.alpha)
            love.graphics.circle("fill", ox + p.x, oy + p.y, p.size)
        end
    elseif kind == Weather.PETAL then
        for _, p in ipairs(st.particles) do
            love.graphics.setColor(0.98, 0.72, 0.82, p.alpha)
            love.graphics.push()
            love.graphics.translate(ox + p.x, oy + p.y)
            love.graphics.rotate(p.phase * (p.spin or 2)) -- pétala girando
            love.graphics.ellipse("fill", 0, 0, p.size, p.size * 0.45)
            love.graphics.pop()
        end
    end

    love.graphics.setColor(1, 1, 1, 1)
end

function Weather.draw()
    local w, h = screenSize()
    drawState(state, 0, 0, w, h)
end

function Weather.drawArea(kind, key, ox, oy, w, h)
    key = tostring(key or "area")
    local st = areaStates[key]
    if not st then
        st = { kind = -1, particles = {}, fog = {}, clouds = {}, birds = {}, lightning = 0, nextFlash = 2, time = 0 }
        areaStates[key] = st
    end
    kind = normalize(kind)
    if st.kind ~= kind then reset(kind, st, math.max(1, w or 1), math.max(1, h or 1)) end
    drawState(st, ox or 0, oy or 0, math.max(1, w or 1), math.max(1, h or 1))
end

return Weather
