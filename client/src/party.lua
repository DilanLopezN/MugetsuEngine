-- HUD de grupo: lista de membros (nome + barra de HP) no canto superior esquerdo.
-- Popup de convite (Y aceita / N recusa). Convidar = clicar num jogador + tecla P.

local Party = {}
Party.__index = Party

function Party.new(api)
    local self = setmetatable({}, Party)
    self.api = api      -- { invite=fn(idx), accept=fn(), decline=fn(), leave=fn() }
    self.members = {}   -- { idx, name, hp, maxHp, level }
    self.invite = nil   -- { idx, name } convite pendente
    return self
end

function Party:setMembers(list) self.members = list end
function Party:clear() self.members = {} end
function Party:setInvite(idx, name) self.invite = { idx = idx, name = name } end

function Party:keypressed(key)
    if self.invite then
        if key == "y" then self.api.accept(); self.invite = nil; return true
        elseif key == "n" then self.api.decline(); self.invite = nil; return true end
    end
    return false
end

function Party:draw()
    -- lista de membros
    if #self.members > 0 then
        local x, y = 12, 32
        love.graphics.setColor(0, 0, 0, 0.45)
        love.graphics.rectangle("fill", x - 4, y - 4, 160, #self.members * 34 + 22)
        love.graphics.setColor(0.7, 1, 0.7)
        love.graphics.print("Grupo (L sai)", x, y); y = y + 18
        for _, m in ipairs(self.members) do
            love.graphics.setColor(1, 1, 1)
            love.graphics.print(("%s  Lv%d"):format(m.name, m.level or 1), x, y)
            local frac = m.maxHp > 0 and m.hp / m.maxHp or 0
            love.graphics.setColor(0.15, 0.15, 0.15)
            love.graphics.rectangle("fill", x, y + 16, 150, 8)
            love.graphics.setColor(0.8, 0.2, 0.2)
            love.graphics.rectangle("fill", x, y + 16, 150 * math.max(0, math.min(1, frac)), 8)
            y = y + 34
        end
        love.graphics.setColor(1, 1, 1)
    end
    -- popup de convite
    if self.invite then
        local w, h = love.graphics.getDimensions()
        local bw, bh = 320, 80
        local bx, by = (w - bw) / 2, h / 2 - 120
        love.graphics.setColor(0, 0, 0, 0.85)
        love.graphics.rectangle("fill", bx, by, bw, bh, 6, 6)
        love.graphics.setColor(0.5, 0.9, 0.6)
        love.graphics.rectangle("line", bx, by, bw, bh, 6, 6)
        love.graphics.setColor(1, 1, 1)
        love.graphics.printf(self.invite.name .. " convidou você para um grupo.", bx + 10, by + 16, bw - 20, "center")
        love.graphics.printf("[Y] Aceitar      [N] Recusar", bx + 10, by + 48, bw - 20, "center")
        love.graphics.setColor(1, 1, 1)
    end
end

return Party
