# FSM Design

Simple priority-based state machine. Each tick the engine walks the list top-to-bottom and activates the first state whose `canEnter()` returns true.

---

## States (priority order)

| Priority | State  | canEnter condition |
|----------|--------|--------------------|
| 1 (high) | FLEE   | `hordeDetected` OR `injured AND zombieNearby` |
| 2        | HEAL   | `injured AND npcHasBandage AND NOT zombieNearby` |
| 3        | COMBAT | `zombieNearby AND NOT hordeDetected AND closestZombieDistance <= 5` |
| 4        | LOOT   | `NOT zombieNearby AND insideBuilding AND lootNearby` |
| 5 (low)  | FOLLOW | always true — default fallback, never skipped |

---

## State behaviours

### FOLLOW (always active when no higher state can enter)
- Walk/run toward player, stop at 4 tiles
- Mirror player sneak state
- Stuck detection: safety teleport to player after 5 ticks with no position change

### COMBAT
- Face nearest zombie
- Run toward it (combat stubs for Phase 2)

### FLEE
- Run away from player direction — put player between NPC and zombies
- If dist to player > 15 tiles, stop fleeing

### HEAL
- Stand still, play heal animation (stub)
- Consume bandage from inventory
- Exit when `NOT injured`

### LOOT
- Scans nearby squares (radius 5) for containers holding food or bandages
- Queues `ISWalkToTimedAction` → `ISInventoryTransferAction` for the closest wanted item
- 3-update-cycle cooldown between grabs to let actions complete
- Exits automatically when `lootNearby` flips false or `zombieNearby`

---

## Variables used

Only a subset of WorldContext is needed for this first pass:

| Variable | Used by |
|---|---|
| `zombieNearby` | FLEE, HEAL, COMBAT, LOOT exit |
| `hordeDetected` | FLEE enter |
| `injured` | FLEE, HEAL enter |
| `npcHasBandage` | HEAL enter |
| `insideBuilding` | LOOT enter |
| `lootNearby` | LOOT enter/exit |
| `playerDistance` | FOLLOW movement |
| `combatTimeout` | (future: exit COMBAT when clear) |

---

## Transition diagram

```
          ┌─────────────────────────────────────┐
          │           every tick                │
          ▼                                     │
    hordeDetected?  ──yes──►  FLEE  ◄──────────┤
    injured+zombies?                            │
          │ no                                  │
          ▼                                     │
    injured+bandage+safe? ──yes──►  HEAL        │
          │ no                                  │
          ▼                                     │
    zombieNearby?  ──yes──►  COMBAT             │
          │ no                                  │
          ▼                                     │
    inside+loot?  ──yes──►  LOOT                │
          │ no                                  │
          ▼                                     │
         FOLLOW  ────────────────────────────── ┘
```

---

## Invincibility (Phase 1)

The companion is permanently invincible: `bodyPart:RestoreToFullHealth()` is called on all
body parts every FSM tick (~1 s). This clears damage, bleeding, and infection.
Removed in Phase 2 when proper health/morale systems are wired.

---

## What is NOT in scope (Phase 1 FSM)

- Speech / dialogue triggers
- Trust or morale effects on state thresholds
- Guard state (perimeter patrol)
- Actual weapon swing in COMBAT (animation stub only)
