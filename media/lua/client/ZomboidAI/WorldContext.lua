-- Collects a categorised game-state snapshot for the companion FSM and LLM context.
-- WorldContext.collect(npc, player, memory) — memory is companion.memory, updated in-place
-- for cross-tick state. All fields have safe defaults; callers never need nil-checks.

local WorldContext = {}

local ZOMBIE_SCAN_RADIUS = 15
local LOOT_SCAN_RADIUS   = 5
local HORDE_THRESHOLD    = 8

-- Returns default when fn() errors or returns nil.
local function safe(fn, default)
    local ok, val = pcall(fn)
    return (ok and val ~= nil) and val or default
end

-- ─── Private helpers ──────────────────────────────────────────────────────────

-- Iterates all body parts; returns true if any is bleeding.
-- API confirmed: getBodyDamage():getBodyParts() + bodyPart:bleeding() (ISHealthPanel.lua:293,702)
local function isCharacterBleeding(isoObj)
    return safe(function()
        local parts = isoObj:getBodyDamage():getBodyParts()
        if parts == nil then return false end
        for i = 0, parts:size() - 1 do
            local bp = parts:get(i)
            if bp ~= nil and bp:bleeding() then return true end
        end
        return false
    end, false)
end

-- Single pass over the zombie list — returns count and closest distance within radius.
local function scanZombies(isoObj, radius)
    local count   = 0
    local minDist = 999.0
    local ox, oy  = isoObj:getX(), isoObj:getY()
    local zombies = getCell():getZombieList()
    if zombies == nil then return 0, 999.0 end
    for i = 0, zombies:size() - 1 do
        local z = zombies:get(i)
        if z ~= nil and z:isAlive() then
            local dx = z:getX() - ox
            local dy = z:getY() - oy
            local d  = math.sqrt(dx*dx + dy*dy)
            if d <= radius then
                count = count + 1
                if d < minDist then minDist = d end
            end
        end
    end
    return count, minDist
end

local function isInsideBuilding(isoObj)
    local sq = isoObj:getCurrentSquare()
    if sq == nil then return false end
    return not sq:isOutside()
end

local function getRoomType(isoObj)
    local sq = isoObj:getCurrentSquare()
    if sq == nil then return "unknown" end
    if sq:isOutside() then return "outside" end
    return safe(function()
        local room = sq:getRoom()
        if room == nil then return "room" end
        local def = room:getRoomDef()
        if def == nil then return "room" end
        return def:getName() or "room"
    end, "room")
end

local function isNight()
    return safe(function()
        local hour = GameTime.getInstance():getTimeOfDay()
        return hour < 6.0 or hour >= 21.0
    end, false)
end

local function isRaining()
    return safe(function()
        return getClimateManager():getRainIntensity() > 0.05
    end, false)
end

-- getLightLevel() does not exist on IsoGridSquare in build 41.
-- Approximate: dim at night or when raining, full otherwise.
local function getLightLevel(nightTime, raining)
    if nightTime and raining then return 0.2 end
    if nightTime then return 0.4 end
    if raining    then return 0.7 end
    return 1.0
end

-- Checks if isoObj is inside the local player's claimed safehouse.
local function isInsideSafehouse(isoObj)
    return safe(function()
        local player = getSpecificPlayer(0)
        if player == nil then return false end
        local sh = SafeHouse.hasSafehouse(player:getUsername())
        if sh == nil then return false end
        return sh:isInside(math.floor(isoObj:getX()), math.floor(isoObj:getY()))
    end, false)
end

local function invHasFood(inv)
    local items = inv:getItems()
    for i = 0, items:size() - 1 do
        local item = items:get(i)
        if item ~= nil and item:IsFood() then return true end
    end
    return false
end

local function invHasBandage(inv)
    local items = inv:getItems()
    for i = 0, items:size() - 1 do
        local item = items:get(i)
        if item ~= nil then
            local t = item:getType():lower()
            if string.find(t, "bandage") or string.find(t, "disinfect") or
               string.find(t, "plaster")  or string.find(t, "suture") then
                return true
            end
        end
    end
    return false
end

local function invHasAmmo(inv)
    local items = inv:getItems()
    for i = 0, items:size() - 1 do
        local item = items:get(i)
        if item ~= nil then
            local t = item:getType():lower()
            if string.find(t, "ammo") or string.find(t, "bullet") or string.find(t, "shell") then
                return true
            end
        end
    end
    return false
end

local function isWantedItem(item)
    if item:IsFood() then return true end
    local t = item:getType():lower()
    return string.find(t, "bandage")   ~= nil
        or string.find(t, "disinfect") ~= nil
        or string.find(t, "plaster")   ~= nil
        or string.find(t, "suture")    ~= nil
end

local function hasLootNear(isoObj, radius)
    local ox = math.floor(isoObj:getX())
    local oy = math.floor(isoObj:getY())
    local oz = math.floor(isoObj:getZ())
    for dx = -radius, radius do
        for dy = -radius, radius do
            local sq = getCell():getGridSquare(ox + dx, oy + dy, oz)
            if sq ~= nil then
                local objs = sq:getObjects()
                for i = 0, objs:size() - 1 do
                    local obj = objs:get(i)
                    if obj ~= nil then
                        local container = obj:getContainer()
                        if container ~= nil and not container:isEmpty() then
                            local items = container:getItems()
                            for j = 0, items:size() - 1 do
                                local item = items:get(j)
                                if item ~= nil and isWantedItem(item) then
                                    return true
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    return false
end

local function getWeaponDurability(isoObj)
    return safe(function()
        local weapon = isoObj:getPrimaryHandItem()
        if weapon == nil or not weapon:isWeapon() then return 1.0 end
        local maxCond = weapon:getConditionMax()
        if maxCond == nil or maxCond == 0 then return 1.0 end
        return weapon:getCondition() / maxCond
    end, 1.0)
end

-- ─── Public API ───────────────────────────────────────────────────────────────

-- memory: AICompanion.memory — persists cross-tick state; initialised safely on first call.
function WorldContext.collect(npc, player, memory)
    memory = memory or {}
    if memory.lastEnemySeenTick == nil then memory.lastEnemySeenTick = 0 end
    if memory.lastPlayerCommand == nil then memory.lastPlayerCommand  = "none" end
    if memory.lastLootBuilding  == nil then memory.lastLootBuilding   = nil end
    if memory.recentDamage      == nil then memory.recentDamage       = false end
    if memory.dmgCooldown       == nil then memory.dmgCooldown        = 0 end
    if memory.lastNpcHealth     == nil then memory.lastNpcHealth      = 1.0 end
    if memory.combatTimeout     == nil then memory.combatTimeout      = 0 end
    if memory.tick              == nil then memory.tick               = 0 end
    memory.tick = memory.tick + 1

    local ctx = {
        -- 👤 Player
        playerDistance = 0.0,   -- tiles between NPC and player
        playerHealth   = 1.0,   -- 0.0–1.0
        playerBleeding = false,
        playerRunning  = false,
        playerInCombat = false,
        playerInside   = false,
        playerSleeping = false,
        playerVehicle  = false,

        -- 🧟 Threat
        zombieNearby          = false,
        zombieCount           = 0,
        closestZombieDistance = 999.0,
        beingAttacked         = false,
        hordeDetected         = false,
        lineOfSightToEnemy    = false,
        enemyInsideSafezone   = false,

        -- 🏠 Environment
        insideBuilding  = false,
        insideSafehouse = false,
        nightTime       = false,
        raining         = false,
        roomType        = "outside",
        lightLevel      = 1.0,
        doorOpen        = false,  -- placeholder
        windowBroken    = false,  -- placeholder

        -- 🍔 Needs / Survival (NPC)
        npcHasFood       = false,
        npcHasBandage    = false,
        lootNearby       = false,
        hungry           = false,
        thirsty          = false,
        tired            = false,
        panic            = false,
        injured          = false,
        infected         = false,
        ammoLow          = false,
        weaponDurability = 1.0,

        -- 🧠 Memory / Context
        lastEnemySeenTime = 0,
        lastPlayerCommand = "none",
        lastLootBuilding  = nil,
        recentDamage      = false,
        combatTimeout     = 0,
        trustedPlayer     = false,
    }

    if npc == nil or player == nil then return ctx end

    -- ── 👤 Player ──────────────────────────────────────────────────────────────
    local pdx = npc:getX() - player:getX()
    local pdy = npc:getY() - player:getY()
    local pdz = npc:getZ() - player:getZ()
    ctx.playerDistance = math.sqrt(pdx*pdx + pdy*pdy + pdz*pdz*2)
    ctx.playerHealth   = player:getBodyDamage():getHealth() / 100.0
    ctx.playerBleeding = isCharacterBleeding(player)
    ctx.playerRunning  = safe(function() return player:isRunning() end, false)
    ctx.playerInCombat = player:isAttacking() or player:isAiming()
    ctx.playerInside   = isInsideBuilding(player)
    ctx.playerSleeping = safe(function() return player:isAsleep() end, false)
    ctx.playerVehicle  = player:getVehicle() ~= nil

    -- ── 🧟 Threat ──────────────────────────────────────────────────────────────
    local zCount, zClosest    = scanZombies(npc, ZOMBIE_SCAN_RADIUS)
    ctx.zombieCount           = zCount
    ctx.closestZombieDistance = zClosest
    ctx.zombieNearby          = zCount > 0
    ctx.hordeDetected         = zCount >= HORDE_THRESHOLD
    ctx.lineOfSightToEnemy    = ctx.zombieNearby          -- approximate: in range ≈ LOS
    ctx.enemyInsideSafezone   = ctx.zombieNearby and isInsideBuilding(npc)

    -- beingAttacked: health dropped since last tick
    local npcHP              = npc:getBodyDamage():getHealth() / 100.0
    ctx.beingAttacked        = npcHP < memory.lastNpcHealth
    memory.lastNpcHealth     = npcHP

    -- lastEnemySeenTime: ticks since a zombie was last within scan radius
    if ctx.zombieNearby then
        memory.lastEnemySeenTick = memory.tick
    end
    ctx.lastEnemySeenTime = memory.tick - memory.lastEnemySeenTick

    -- combatTimeout: ticks since the threat cleared
    if ctx.zombieNearby then
        memory.combatTimeout = 0
    else
        memory.combatTimeout = memory.combatTimeout + 1
    end
    ctx.combatTimeout = memory.combatTimeout

    -- recentDamage: true for ~10 ticks after taking damage
    if ctx.beingAttacked then
        memory.recentDamage = true
        memory.dmgCooldown  = 10
    elseif memory.dmgCooldown > 0 then
        memory.dmgCooldown  = memory.dmgCooldown - 1
        memory.recentDamage = memory.dmgCooldown > 0
    else
        memory.recentDamage = false
    end
    ctx.recentDamage = memory.recentDamage

    -- ── 🏠 Environment ─────────────────────────────────────────────────────────
    ctx.insideBuilding  = isInsideBuilding(npc)
    ctx.insideSafehouse = isInsideSafehouse(npc)
    ctx.nightTime       = isNight()
    ctx.raining         = isRaining()
    ctx.roomType        = getRoomType(npc)
    ctx.lightLevel      = getLightLevel(ctx.nightTime, ctx.raining)

    -- ── 🍔 Needs / Survival ────────────────────────────────────────────────────
    local stats = safe(function() return npc:getStats() end, nil)
    if stats ~= nil then
        ctx.hungry  = stats:getHunger()  > 0.5
        ctx.thirsty = stats:getThirst()  > 0.5
        ctx.tired   = stats:getFatigue() > 0.7
        local panicVal = safe(function() return stats:getPanic() end, 0)
        ctx.panic   = panicVal > 10
    end
    ctx.injured  = npcHP < 0.7
    ctx.infected = safe(function() return npc:getBodyDamage():getFakeInfectionLevel() > 0 end, false)
    ctx.weaponDurability = getWeaponDurability(npc)

    local inv = npc:getInventory()
    if inv ~= nil then
        ctx.npcHasFood    = invHasFood(inv)
        ctx.npcHasBandage = invHasBandage(inv)
        ctx.ammoLow       = not invHasAmmo(inv)
    end

    -- Loot scan only when safe and inside (avoids scan cost mid-combat)
    if not ctx.zombieNearby and ctx.insideBuilding then
        ctx.lootNearby = hasLootNear(npc, LOOT_SCAN_RADIUS)
    end

    -- ── 🧠 Memory / Context ────────────────────────────────────────────────────
    ctx.lastPlayerCommand = memory.lastPlayerCommand
    ctx.lastLootBuilding  = memory.lastLootBuilding
    ctx.trustedPlayer     = (memory.trust or 50) >= 40

    return ctx
end

function WorldContext.format(ctx)
    return string.format(
        "[P] dist=%.1f HP=%.0f%% bleed=%s run=%s cbt=%s pIn=%s slp=%s veh=%s | " ..
        "[Z] n=%d cls=%.1f horde=%s hit=%s | " ..
        "[E] safe=%s night=%s rain=%s room=%s lt=%.2f | " ..
        "[N] in=%s food=%s band=%s loot=%s hun=%s thr=%s trd=%s pan=%s inj=%s inf=%s ammo=%s wpn=%.0f%% | " ..
        "[M] enemy=%d cmd=%s dmg=%s cTO=%d trust=%s",
        ctx.playerDistance, ctx.playerHealth * 100,
        tostring(ctx.playerBleeding), tostring(ctx.playerRunning),
        tostring(ctx.playerInCombat), tostring(ctx.playerInside),
        tostring(ctx.playerSleeping), tostring(ctx.playerVehicle),
        ctx.zombieCount, ctx.closestZombieDistance,
        tostring(ctx.hordeDetected), tostring(ctx.beingAttacked),
        tostring(ctx.insideSafehouse),
        tostring(ctx.nightTime), tostring(ctx.raining),
        ctx.roomType, ctx.lightLevel,
        tostring(ctx.insideBuilding),
        tostring(ctx.npcHasFood), tostring(ctx.npcHasBandage),
        tostring(ctx.lootNearby), tostring(ctx.hungry),
        tostring(ctx.thirsty), tostring(ctx.tired), tostring(ctx.panic),
        tostring(ctx.injured), tostring(ctx.infected),
        tostring(ctx.ammoLow), ctx.weaponDurability * 100,
        ctx.lastEnemySeenTime, tostring(ctx.lastPlayerCommand),
        tostring(ctx.recentDamage), ctx.combatTimeout,
        tostring(ctx.trustedPlayer)
    )
end

return WorldContext
