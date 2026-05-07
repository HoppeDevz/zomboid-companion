# FSM Design

Simple priority-based state machine. Each tick the engine walks the list top-to-bottom and activates the first state whose `canEnter()` returns true.

---

## States (priority order)

| Priority | State  | canEnter condition |
|----------|--------|--------------------|
| 1 (high) | FLEE   | `hordeDetected` OR `injured AND zombieNearby` |
| 2        | HEAL   | `injured AND npcHasBandage AND NOT zombieNearby` |
| 3        | COMBAT | `zombieNearby AND NOT hordeDetected` |
| 4        | LOOT   | `NOT zombieNearby AND insideBuilding AND lootNearby` |
| 5 (low)  | FOLLOW | always true (default fallback) |

---

## State behaviours

### FOLLOW
- Walk/run toward player, stop at 4 tiles
- Mirror player sneak state
- Teleport to player if stuck for 5+ ticks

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
- Move to nearest non-empty container
- Pick up food and bandages only
- Exit when `NOT lootNearby` or `zombieNearby`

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

## What is NOT in scope (Phase 1 FSM)

- Speech / dialogue triggers
- Trust or morale effects on state thresholds
- Guard state (perimeter patrol)
- Actual weapon swing in COMBAT (animation stub only)
