require("ZomboidAI/AIConstants")

local FollowState = {}
FollowState.__index = FollowState
FollowState.name    = "FOLLOW"

local function offsetTowardTarget(npcCoord, targetCoord, offset)
    if npcCoord > targetCoord then return targetCoord + offset
    else return targetCoord - offset end
end

local function findNearbySquare(player)
    local px = math.floor(player:getX())
    local py = math.floor(player:getY())
    local pz = math.floor(player:getZ())
    local offsets = {{2,0},{-2,0},{0,2},{0,-2},{1,1},{-1,1},{1,-1},{3,0},{-3,0}}
    for _, o in ipairs(offsets) do
        local sq = getCell():getGridSquare(px + o[1], py + o[2], pz)
        if sq ~= nil then return sq end
    end
    return nil
end

function FollowState:canEnter(ctx) return true end

function FollowState:enter(companion, npc, player)
    npc:NPCSetRunning(false)
end

function FollowState:exit(companion, npc, player)
    npc:NPCSetRunning(false)
    ISTimedActionQueue.clear(npc)
end

function FollowState:update(companion, npc, player, ctx)
    local C  = ZomboidAI.Constants
    local nx = npc:getX()
    local ny = npc:getY()

    npc:setSneaking(player:isSneaking())

    -- Stuck detection
    if companion.lastX == nx and companion.lastY == ny and companion.isForcedMove then
        companion.stuckCalls = companion.stuckCalls + 1
        print("[ZomboidAI] FOLLOW stuck " .. companion.stuckCalls .. "/" .. C.STUCK_CALLS)
    else
        companion.stuckCalls = 0
    end
    companion.lastX = nx
    companion.lastY = ny

    if companion.stuckCalls >= C.STUCK_CALLS then
        local sq = findNearbySquare(player)
        if sq ~= nil then
            npc:setX(sq:getX())
            npc:setY(sq:getY())
            npc:setZ(sq:getZ())
            print("[ZomboidAI] FOLLOW teleported to player")
        end
        companion.stuckCalls   = 0
        companion.isForcedMove = false
        return
    end

    local dist = ctx.playerDistance

    if dist <= C.FOLLOW_DISTANCE then
        npc:faceThisObject(player)
        npc:NPCSetRunning(false)
        companion.isForcedMove = false
        return
    end

    local offset  = ZombRand(1, C.FOLLOW_DISTANCE)
    local targetX = offsetTowardTarget(nx, player:getX(), offset)
    local targetY = offsetTowardTarget(ny, player:getY(), offset)

    local targetSquare = getCell():getGridSquare(
        math.floor(targetX), math.floor(targetY), math.floor(player:getZ())
    )
    if targetSquare == nil then return end

    ISTimedActionQueue.clear(npc)

    local shouldRun = dist > C.RUN_DISTANCE
    npc:NPCSetRunning(shouldRun)
    companion.isForcedMove = shouldRun

    ISTimedActionQueue.add(ISWalkToTimedAction:new(npc, targetSquare))
end

return FollowState
