local LootState = {}
LootState.__index = LootState
LootState.name    = "LOOT"

function LootState:canEnter(ctx)
    return not ctx.zombieNearby and ctx.insideBuilding and ctx.lootNearby
end

function LootState:enter(companion, npc, player)
    ISTimedActionQueue.clear(npc)
    npc:NPCSetRunning(false)
    companion.isForcedMove = false
end

function LootState:exit(companion, npc, player) end

function LootState:update(companion, npc, player, ctx)
    -- Phase 2: find nearest non-empty container, walk to it, pick up food and bandages
end

return LootState
