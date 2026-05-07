# Phase 1 — Implementation Flow

This document describes what the mod actually does right now: how the companion NPC is spawned, how it follows the player, and how its data is saved and restored across sessions.

---

## Files

| File | Role |
|---|---|
| `media/lua/client/ZomboidAI/AIConstants.lua` | Tuning values (distances, tick intervals) |
| `media/lua/client/ZomboidAI/AICompanion.lua` | Companion data class |
| `media/lua/client/ZomboidAI/CompanionManager.lua` | All runtime logic: spawn, follow, persistence |

---

## 1. Startup

```
Events.OnGameStart fires
        │
        ▼
onGameStart()
  ├── loadCompanionData()          -- check ModData for a saved companion
  │     ├── found  → restore name, traits, trust, fear, morale
  │     └── not found → use defaults (Maya, cautious/loyal, trust=50)
  ├── AICompanion.new(params)      -- create the in-memory companion object
  └── manager.spawnCountdown = 60 -- queue spawn, don't spawn yet
```

The 60-tick delay exists because `OnGameStart` fires before the world cell is fully ready. Attempting `IsoPlayer.new` too early can place the NPC on an unloaded square.

---

## 2. NPC Spawn

```
OnTick fires every tick
        │
        ├── spawnCountdown > 0  → decrement and return
        └── spawnCountdown == 0 → spawnCompanion()

spawnCompanion()
  ├── getSpecificPlayer(0)              -- get the local player
  ├── findSpawnSquare(player)
  │     └── try offsets {±2,0}, {0,±2}, {±1,±1}, {±3,0}
  │           └── return first non-nil IsoGridSquare
  ├── SurvivorFactory.CreateSurvivor(nil, isFemale)
  ├── SurvivorFactory.randomName(desc)  -- generate engine name
  ├── IsoPlayer.new(cell, desc, x, y, z)
  ├── npc:setNPC(true)                  -- mark as NPC, not player-controlled
  ├── npc:setSceneCulled(false)         -- keep visible off-screen
  ├── npc:setBlockMovement(true)        -- prevent player input takeover
  ├── npc:setForname("Maya")            -- override with companion name
  ├── npc:LevelPerk(Strength ×2)
  ├── npc:LevelPerk(Fitness  ×2)
  └── saveCompanionData()               -- persist immediately after spawn
```

If `IsoPlayer.new` returns nil or no square is found, the countdown is reset and spawn is retried after another 60 ticks.

> **Note:** `isSolidFloor=false` in the logs is expected. Z defaults to 0 (ground floor). The solid floor check is only used to inherit the square's Z when spawning on upper floors.

---

## 3. Follow Loop

`updateFollow` runs every 30 ticks (~1 second). It is gated by `tickCount % UPDATE_TICKS` inside `onTick`.

```
updateFollow(companion)
  │
  ├── guard: npc nil?     → skip
  ├── guard: player nil?  → skip
  ├── guard: npc dead?    → skip
  │
  ├── npc:setSneaking(player:isSneaking())   -- mirror sneak state
  │
  ├── stuck detection
  │     └── if isForcedMove AND position unchanged → stuckCalls++
  │           └── stuckCalls >= 5 → safety teleport next to player
  │
  ├── dist = distBetween(npc, player)
  │     └── sqrt(dx² + dy² + dz²×2)   -- z weighted for multi-floor
  │
  ├── dist <= FOLLOW_DISTANCE (4 tiles)
  │     └── npc:faceThisObject(player) → idle, stop
  │
  └── dist > FOLLOW_DISTANCE
        ├── pick a target tile 1–4 tiles short of the player
        │     (so the NPC stands beside the player, not on top)
        ├── ISTimedActionQueue.clear(npc)
        ├── dist > RUN_DISTANCE (10 tiles) → NPCSetRunning(true)
        └── ISTimedActionQueue.add(ISWalkToTimedAction:new(npc, targetSquare))
```

### Distance thresholds

| Constant | Value | Meaning |
|---|---|---|
| `FOLLOW_DISTANCE` | 4 tiles | NPC stops moving, faces player |
| `RUN_DISTANCE` | 10 tiles | NPC switches from walk to run |
| `STUCK_CALLS` | 5 calls | ~5 seconds before safety teleport |
| `UPDATE_TICKS` | 30 ticks | Path recalculated every ~1 second |

---

## 4. Data Persistence

Companion state is stored in PZ's `ModData` system under the key `ZomboidAI_Companion`. This table is saved automatically with the game save.

### What is saved

| Field | Type | Notes |
|---|---|---|
| `spawned` | bool | Whether a companion has ever been spawned |
| `name` | string | Display name shown above the NPC |
| `isFemale` | bool | Controls body model and generated appearance |
| `outfit` | string or nil | Named outfit preset; nil = default |
| `traits` | table | String list used in LLM prompts (Phase 2) |
| `trust` | number 0–100 | Relationship stat (Phase 4) |
| `fear` | number 0–100 | Fear of player (Phase 4) |
| `morale` | number 0–100 | Morale stat (Phase 4) |

### What is NOT saved

- The `IsoPlayer` object itself — it is re-created on every load.
- Position — the NPC always re-spawns next to the player.
- Runtime state (`isForcedMove`, `stuckCalls`, tick counters).

### Save / load sequence

```
Session A ends  → ModData persists automatically with the game save

Session B starts
  OnGameStart → loadCompanionData() reads ModData
  spawnCountdown fires → spawnCompanion() re-creates the IsoPlayer
  saveCompanionData() writes ModData again (in case fields changed)
```

---

## 5. Known Limitations (Phase 1)

- NPC always re-spawns at the player's position on load, regardless of where it was when the game was saved.
- No combat behaviour — the NPC will not attack zombies.
- No dialogue — no speech bubbles yet.
- No outfit customisation — default PZ survivor appearance.
- Single companion only — `CompanionManager` holds one `companion` slot.
