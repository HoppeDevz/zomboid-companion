require("ZomboidAI/AIConstants")

local FleeState = {}
FleeState.__index = FleeState
FleeState.name    = "FLEE"

local function offsetTowardTarget(npcCoord, targetCoord, offset)
    if npcCoord > targetCoord then return targetCoord + offset
    else return targetCoord - offset end
end

function FleeState:canEnter(ctx)
    return ctx.hordeDetected or (ctx.injured and ctx.zombieNearby)
end

function FleeState:enter(companion, npc, player)
    ISTimedActionQueue.clear(npc)
    npc:NPCSetRunning(true)
    companion.isForcedMove = true
end

function FleeState:exit(companion, npc, player)
    npc:NPCSetRunning(false)
    companion.isForcedMove = false
end

function FleeState:update(companion, npc, player, ctx)
    local C    = ZomboidAI.Constants
    local dist = ctx.playerDistance

    if dist <= C.FOLLOW_DISTANCE then
        npc:faceThisObject(player)
        return
    end

    local nx = npc:getX()
    local ny = npc:getY()

    -- Run directly toward the player (player = safest direction)
    local targetX = offsetTowardTarget(nx, player:getX(), 1)
    local targetY = offsetTowardTarget(ny, player:getY(), 1)

    local targetSquare = getCell():getGridSquare(
        math.floor(targetX), math.floor(targetY), math.floor(player:getZ())
    )
    if targetSquare == nil then return end

    ISTimedActionQueue.clear(npc)
    npc:NPCSetRunning(true)
    companion.isForcedMove = true
    ISTimedActionQueue.add(ISWalkToTimedAction:new(npc, targetSquare))
end

return FleeState
