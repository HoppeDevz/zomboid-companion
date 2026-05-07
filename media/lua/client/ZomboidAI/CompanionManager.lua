require("ZomboidAI/AIConstants")
local AICompanion    = require("ZomboidAI/AICompanion")
local AIStateMachine = require("ZomboidAI/AIStateMachine")
local WorldContext   = require("ZomboidAI/WorldContext")
local FollowState    = require("ZomboidAI/States/FollowState")
local FleeState      = require("ZomboidAI/States/FleeState")
local CombatState    = require("ZomboidAI/States/CombatState")
local HealState      = require("ZomboidAI/States/HealState")
local LootState      = require("ZomboidAI/States/LootState")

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

-- ─── FSM ──────────────────────────────────────────────────────────────────────

local function createFSM()
    -- Priority order: index 1 is checked first, last is always-true fallback
    return AIStateMachine.new({
        FleeState,    -- 1: horde or injured+zombies
        HealState,    -- 2: injured + bandage + safe
        CombatState,  -- 3: zombie close by, manageable
        LootState,    -- 4: safe, inside, loot nearby
        FollowState,  -- 5: default fallback
    })
end

-- ─── Invincibility ───────────────────────────────────────────────────────────

-- Restores all body parts to full health every FSM tick.
-- Effectively makes the companion invincible and immune to infection for Phase 1.
-- API confirmed: getBodyParts() ISHealthPanel:293, RestoreToFullHealth() ISHealthPanel:296
local function restoreCompanionHealth(npc)
    local ok, parts = pcall(function() return npc:getBodyDamage():getBodyParts() end)
    if not ok or parts == nil then return end
    for i = 0, parts:size() - 1 do
        local bp = parts:get(i)
        if bp ~= nil then
            pcall(function() bp:RestoreToFullHealth() end)
        end
    end
end

-- ─── Tick ─────────────────────────────────────────────────────────────────────

local function onTick()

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

    local companion = manager.companion
    local npc       = companion.isoPlayer
    local player    = getPlayer()

    if npc == nil or player == nil or not npc:isAlive() then return end

    restoreCompanionHealth(npc)

    companion.memory.trust = companion.trust
    local ctx = WorldContext.collect(npc, player, companion.memory)
    log("ctx: " .. WorldContext.format(ctx))

    companion.fsm:update(companion, npc, player, ctx)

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

    manager.companion     = AICompanion.new(params)
    manager.companion.fsm = createFSM()
    manager.spawnCountdown = ZomboidAI.Constants.SPAWN_DELAY_TICKS
    log("onGameStart: spawn queued in " ..
        tostring(ZomboidAI.Constants.SPAWN_DELAY_TICKS) .. " ticks")

end

Events.OnGameStart.Add(onGameStart)
Events.OnTick.Add(onTick)
