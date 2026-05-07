local LootState = {}
LootState.__index = LootState
LootState.name    = "LOOT"

local LOOT_RADIUS   = 5
local LOOT_COOLDOWN = 3  -- FSM update cycles (~3 s) between grab attempts

local function isWanted(item)
    if item:IsFood() then return true end
    local t = item:getType():lower()
    return string.find(t, "bandage")   ~= nil
        or string.find(t, "disinfect") ~= nil
        or string.find(t, "plaster")   ~= nil
        or string.find(t, "suture")    ~= nil
end

-- Scans nearby squares; returns { item, container } for the closest wanted item, or nil.
local function findNearestWanted(npc)
    local ox   = math.floor(npc:getX())
    local oy   = math.floor(npc:getY())
    local oz   = math.floor(npc:getZ())
    local best = nil
    local bestD = 999

    for dx = -LOOT_RADIUS, LOOT_RADIUS do
        for dy = -LOOT_RADIUS, LOOT_RADIUS do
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
                                if item ~= nil and isWanted(item) then
                                    local d = math.sqrt(dx*dx + dy*dy)
                                    if d < bestD then
                                        bestD = d
                                        best  = { item = item, container = container }
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    return best
end

local function logInventory(npc)
    local inv = npc:getInventory()
    if inv == nil then print("[ZomboidAI] LOOT inv=nil"); return end
    local cap   = inv:getCapacity()
    local used  = inv:getCapacityWeight()
    local items = inv:getItems()
    local count = items:size()
    local summary = {}
    for i = 0, math.min(count - 1, 9) do
        local item = items:get(i)
        if item ~= nil then summary[#summary + 1] = item:getType() end
    end
    local more = count > 10 and (" +" .. (count - 10) .. " more") or ""
    print(string.format("[ZomboidAI] LOOT inv: %d items  %.1f/%.1f kg  [%s%s]",
        count, used, cap, table.concat(summary, ", "), more))
end

-- ─── State interface ──────────────────────────────────────────────────────────

function LootState:canEnter(ctx)
    return not ctx.zombieNearby
        and ctx.insideBuilding
        and ctx.lootNearby
        and ctx.playerDistance <= 12
end

function LootState:enter(companion, npc, player)
    ISTimedActionQueue.clear(npc)
    npc:NPCSetRunning(false)
    companion.isForcedMove = false
    companion.lootCooldown = 0
    logInventory(npc)
end

function LootState:exit(companion, npc, player)
    companion.lootCooldown = 0
    logInventory(npc)
end

function LootState:update(companion, npc, player, ctx)
    companion.lootCooldown = (companion.lootCooldown or 0) - 1
    if companion.lootCooldown > 0 then return end

    local inv = npc:getInventory()
    if inv == nil then return end

    local result = findNearestWanted(npc)
    if result == nil then
        companion.lootCooldown = 1
        return
    end

    local itemW = result.item:getActualWeight()
    local cap   = inv:getCapacity()
    local used  = inv:getCapacityWeight()
    if cap < (used + itemW) then
        print(string.format("[ZomboidAI] LOOT skipped %s: inv full (%.1f/%.1f)",
            result.item:getType(), used, cap))
        companion.lootCooldown = LOOT_COOLDOWN
        return
    end

    local grabbed = false
    pcall(function()
        result.container:DoRemoveItem(result.item)
        inv:AddItem(result.item)
        grabbed = true
    end)

    if grabbed then
        local name = result.item:getDisplayName()
        pcall(function() HaloTextHelper.addText(npc, "Got " .. name .. "!", 0, 220, 120) end)
        print(string.format("[ZomboidAI] LOOT grabbed: %s  (inv %.1f/%.1f kg)",
            result.item:getType(), inv:getCapacityWeight(), cap))
    else
        print("[ZomboidAI] LOOT transfer failed: " .. result.item:getType())
    end
    companion.lootCooldown = LOOT_COOLDOWN
end

return LootState
