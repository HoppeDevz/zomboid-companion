local HealState = {}
HealState.__index = HealState
HealState.name    = "HEAL"

function HealState:canEnter(ctx)
    return ctx.injured and ctx.npcHasBandage and not ctx.zombieNearby
end

function HealState:enter(companion, npc, player)
    ISTimedActionQueue.clear(npc)
    npc:NPCSetRunning(false)
    companion.isForcedMove = false
end

function HealState:exit(companion, npc, player) end

function HealState:update(companion, npc, player, ctx)
    -- Phase 2: ISApplyBandage per body part, consume bandage item
end

return HealState
