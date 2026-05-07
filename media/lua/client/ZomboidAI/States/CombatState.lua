require("ZomboidAI/AIConstants")

local CombatState = {}
CombatState.__index = CombatState
CombatState.name    = "COMBAT"

local function findClosestZombie(npc)
    local ox, oy  = npc:getX(), npc:getY()
    local zombies = getCell():getZombieList()
    if zombies == nil then return nil end
    local closest, minDist = nil, 999.0
    for i = 0, zombies:size() - 1 do
        local z = zombies:get(i)
        if z ~= nil and z:isAlive() then
            local dx = z:getX() - ox
            local dy = z:getY() - oy
            local d  = math.sqrt(dx*dx + dy*dy)
            if d < minDist then minDist = d; closest = z end
        end
    end
    return closest
end

function CombatState:canEnter(ctx)
    return ctx.zombieNearby
        and not ctx.hordeDetected
        and ctx.closestZombieDistance <= ZomboidAI.Constants.COMBAT_ENGAGE_RANGE
end

function CombatState:enter(companion, npc, player)
    ISTimedActionQueue.clear(npc)
    npc:NPCSetRunning(false)
    companion.isForcedMove = false
end

function CombatState:exit(companion, npc, player)
    npc:NPCSetRunning(false)
end

function CombatState:update(companion, npc, player, ctx)
    local target = findClosestZombie(npc)
    if target ~= nil then
        npc:faceThisObject(target)
    end
    -- Phase 2: trigger weapon swing
end

return CombatState
