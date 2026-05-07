require("ZomboidAI/AIConstants")
local AICompanion  = require("ZomboidAI/AICompanion")
local WorldContext = require("ZomboidAI/WorldContext")

local MODDATA_KEY = "ZomboidAI_Companion"

local manager = {
    companion      = nil,
    spawnCountdown = nil,
    tickCount      = 0,
}

-- ─── Helpers ──────────────────────────────────────────────────────────────────

local function getPlayer()
    return getSpecificPlayer(0)
end

local function log(msg)
    print("[ZomboidAI] " .. tostring(msg))
end

local function offsetTowardTarget(npcCoord, targetCoord, offset)
    if npcCoord > targetCoord then
        return targetCoord + offset
    else
        return targetCoord - offset
    end
end

local function distBetween(a, b)
    local dx = a:getX() - b:getX()
    local dy = a:getY() - b:getY()
    local dz = a:getZ() - b:getZ()
    return math.sqrt(dx*dx + dy*dy + dz*dz*2)
end

-- ─── Spawn ────────────────────────────────────────────────────────────────────

local function findSpawnSquare(player)
    local px = math.floor(player:getX())
    local py = math.floor(player:getY())
    local pz = math.floor(player:getZ())
    log("findSpawnSquare: searching around player at " .. px .. "," .. py .. "," .. pz)
    local offsets = {{2,0},{-2,0},{0,2},{0,-2},{1,1},{-1,1},{1,-1},{3,0},{-3,0}}
    for _, o in ipairs(offsets) do
        local sq = getCell():getGridSquare(px + o[1], py + o[2], pz)
        if sq ~= nil then
            log("findSpawnSquare: found square at " .. tostring(px + o[1]) .. "," .. tostring(py + o[2]))
            return sq
        end
    end
    log("findSpawnSquare: no valid square found")
    return nil
end

local function spawnCompanion(companion)
    log("spawnCompanion: starting for '" .. companion.name .. "'")
    local player = getPlayer()
    if player == nil then
        log("spawnCompanion: player is nil, aborting")
        return false
    end
    log("spawnCompanion: player found at " ..
        tostring(player:getX()) .. "," .. tostring(player:getY()))

    local square = findSpawnSquare(player)
    if square == nil then
        log("spawnCompanion: no valid spawn square found near player")
        return false
    end

    local squareZ = 0
    if square:isSolidFloor() then
        squareZ = square:getZ()
    end
    log("spawnCompanion: using square " ..
        tostring(square:getX()) .. "," .. tostring(square:getY()) .. "," .. tostring(squareZ) ..
        " (isSolidFloor=" .. tostring(square:isSolidFloor()) .. ")")

    log("spawnCompanion: creating SurvivorDesc (isFemale=" .. tostring(companion.isFemale) .. ")")
    local survivorDesc = SurvivorFactory.CreateSurvivor(nil, companion.isFemale)
    SurvivorFactory.randomName(survivorDesc)

    if companion.outfit then
        log("spawnCompanion: applying outfit '" .. companion.outfit .. "'")
        survivorDesc:dressInNamedOutfit(companion.outfit)
    end

    log("spawnCompanion: calling IsoPlayer.new")
    local npc = IsoPlayer.new(
        getWorld():getCell(),
        survivorDesc,
        square:getX(),
        square:getY(),
        squareZ
    )

    if npc == nil then
        log("spawnCompanion: IsoPlayer.new returned nil!")
        return false
    end

    npc:setNPC(true)
    npc:setSceneCulled(false)
    npc:setBlockMovement(true)
    npc:setForname(companion.name)
    npc:setSurname("")
    log("spawnCompanion: NPC flags set (isNPC=" .. tostring(npc:isNPC()) .. ")")

    -- Basic survivability perks
    npc:LevelPerk(Perks.FromString("Strength"))
    npc:LevelPerk(Perks.FromString("Strength"))
    npc:LevelPerk(Perks.FromString("Fitness"))
    npc:LevelPerk(Perks.FromString("Fitness"))
    log("spawnCompanion: perks applied")

    companion.isoPlayer = npc
    companion.lastX     = npc:getX()
    companion.lastY     = npc:getY()

    log("spawnCompanion: SUCCESS — '" .. companion.name .. "' at " ..
        tostring(npc:getX()) .. "," .. tostring(npc:getY()) .. "," .. tostring(npc:getZ()))
    return true
end

-- ─── Persistence ──────────────────────────────────────────────────────────────

local function loadCompanionData()
    local md = ModData.getOrCreate(MODDATA_KEY)
    if not md.spawned then
        log("loadCompanionData: no saved companion found (first run)")
        return nil
    end
    log("loadCompanionData: loaded '" .. tostring(md.name) ..
        "' trust=" .. tostring(md.trust) ..
        " morale=" .. tostring(md.morale))
    return {
        name     = md.name,
        isFemale = md.isFemale ~= false,
        outfit   = md.outfit,
        traits   = md.traits  or {"cautious", "loyal"},
        trust    = md.trust   or 50,
        fear     = md.fear    or 20,
        morale   = md.morale  or 60,
    }
end

local function saveCompanionData(companion)
    local md     = ModData.getOrCreate(MODDATA_KEY)
    md.spawned   = true
    md.name      = companion.name
    md.isFemale  = companion.isFemale
    md.outfit    = companion.outfit
    md.traits    = companion.traits
    md.trust     = companion.trust
    md.fear      = companion.fear
    md.morale    = companion.morale
    log("saveCompanionData: saved '" .. companion.name .. "'")
end

-- ─── Follow ───────────────────────────────────────────────────────────────────

local function updateFollow(companion)
    
    local npc    = companion.isoPlayer
    local player = getPlayer()

    if npc == nil then
        log("updateFollow: isoPlayer is nil, skipping")
        return
    end

    if player == nil then
        log("updateFollow: player is nil, skipping")
        return
    end

    if not npc:isAlive() then
        log("updateFollow: " .. companion.name .. " is dead")
        return
    end

    -- Collect and log world state every update so we can verify data before wiring the FSM
    companion.memory.trust = companion.trust
    local ctx = WorldContext.collect(npc, player, companion.memory)
    log("ctx: " .. WorldContext.format(ctx))

    local C  = ZomboidAI.Constants
    local nx = npc:getX()
    local ny = npc:getY()

    -- Mirror player sneak state
    npc:setSneaking(player:isSneaking())

    -- Stuck detection: if we're supposed to be moving but position hasn't changed
    if companion.lastX == nx and companion.lastY == ny and companion.isForcedMove then
        companion.stuckCalls = companion.stuckCalls + 1
        log("updateFollow: stuck " .. companion.stuckCalls .. "/" .. C.STUCK_CALLS ..
            " at " .. tostring(nx) .. "," .. tostring(ny))
    else
        companion.stuckCalls = 0
    end
    companion.lastX = nx
    companion.lastY = ny

    -- Safety teleport next to player when stuck too long
    if companion.stuckCalls >= C.STUCK_CALLS then
        log("updateFollow: stuck limit reached, teleporting " .. companion.name)
        local sq = findSpawnSquare(player)
        if sq ~= nil then
            npc:setX(sq:getX())
            npc:setY(sq:getY())
            npc:setZ(sq:getZ())
            log("updateFollow: teleported to " ..
                tostring(sq:getX()) .. "," .. tostring(sq:getY()))
        else
            log("updateFollow: teleport failed — no valid square near player")
        end
        companion.stuckCalls   = 0
        companion.isForcedMove = false
        return
    end

    local dist = distBetween(npc, player)

    if dist <= C.FOLLOW_DISTANCE then
        npc:faceThisObject(player)
        npc:NPCSetRunning(false)
        companion.isForcedMove = false
        return
    end

    -- Aim for a spot near but not on top of the player
    local offset  = ZombRand(1, C.FOLLOW_DISTANCE)
    local targetX = offsetTowardTarget(nx, player:getX(), offset)
    local targetY = offsetTowardTarget(ny, player:getY(), offset)
    local targetZ = player:getZ()

    local targetSquare = getCell():getGridSquare(
        math.floor(targetX), math.floor(targetY), math.floor(targetZ)
    )
    if targetSquare == nil then
        log("updateFollow: target square is nil at " ..
            tostring(math.floor(targetX)) .. "," .. tostring(math.floor(targetY)))
        return
    end

    ISTimedActionQueue.clear(npc)

    local shouldRun = dist > C.RUN_DISTANCE
    npc:NPCSetRunning(shouldRun)
    companion.isForcedMove = shouldRun

    log("updateFollow: dist=" .. string.format("%.1f", dist) ..
        " -> " .. (shouldRun and "RUN" or "WALK") ..
        " to " .. tostring(math.floor(targetX)) .. "," .. tostring(math.floor(targetY)))

    ISTimedActionQueue.add(ISWalkToTimedAction:new(npc, targetSquare))

end

-- ─── Tick ─────────────────────────────────────────────────────────────────────

local function onTick()

    -- Wait a short delay after OnGameStart before spawning so the world is ready
    if manager.spawnCountdown ~= nil then
        manager.spawnCountdown = manager.spawnCountdown - 1
        if manager.spawnCountdown <= 0 then
            log("onTick: spawn delay elapsed, attempting spawn")
            manager.spawnCountdown = nil
            local ok = spawnCompanion(manager.companion)
            if ok then
                saveCompanionData(manager.companion)
            else
                log("onTick: spawn failed, retrying in " ..
                    tostring(ZomboidAI.Constants.SPAWN_DELAY_TICKS) .. " ticks")
                manager.spawnCountdown = ZomboidAI.Constants.SPAWN_DELAY_TICKS
            end
        end
        return
    end

    if manager.companion == nil then return end

    manager.tickCount = manager.tickCount + 1
    if manager.tickCount % ZomboidAI.Constants.UPDATE_TICKS ~= 0 then return end

    updateFollow(manager.companion)
    
end

-- ─── Init ─────────────────────────────────────────────────────────────────────

local function onGameStart()

    log("onGameStart: ZomboidAI companion mod loading")

    local saved  = loadCompanionData()
    local params = saved or {
        name     = "Maya",
        isFemale = true,
        traits   = {"cautious", "loyal", "emotionally_exhausted"},
        trust    = 50,
        fear     = 20,
        morale   = 60,
    }

    if saved then
        log("onGameStart: resuming saved companion '" .. params.name .. "'")
    else
        log("onGameStart: first run — using default companion 'Maya'")
    end

    manager.companion      = AICompanion.new(params)
    manager.spawnCountdown = ZomboidAI.Constants.SPAWN_DELAY_TICKS
    log("onGameStart: spawn queued in " ..
        tostring(ZomboidAI.Constants.SPAWN_DELAY_TICKS) .. " ticks")

end

Events.OnGameStart.Add(onGameStart)
Events.OnTick.Add(onTick)
