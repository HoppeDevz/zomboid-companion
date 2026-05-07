# Zomboid AI — Design Document

## Vision

A companion mod that feels like a real survivor, not a chatbot.  
The companion uses an LLM to generate personality, dialogue, and emotional reactions — but the engine handles everything physical: movement, combat, pathfinding, inventory.  
The LLM never touches real-time gameplay. It only whispers *what the companion feels and wants to say*.

---

## What the Companion Does (and Doesn't Do)

| Does | Doesn't |
|---|---|
| Follow and protect the player | Control its own movement directly |
| Comment on events contextually | Talk constantly |
| Help loot nearby containers | Make complex tactical decisions |
| React to fear, hunger, tiredness | Replace the player's gameplay loop |
| Remember important shared moments | Behave like a pure chatbot |
| Have a personality that evolves | Spam the LLM on every tick |

---

## System Architecture

```
Project Zomboid (Lua)
        │
        │  game events, context snapshots
        ▼
  Java Bridge (mod/media/java/)
        │
        │  HTTP POST  http://127.0.0.1:4315/v1/chat/completions
        │  Header: player2-game-key: <Game Client Id>
        ▼
  Player2 Backend (local app)
        │
        │  LLM + memory + logic
        ▼
  JSON response
  { "dialogue": "...", "intent": "..." }
        │
        ▼
  Lua — translate intent → engine behavior
  Engine — movement / combat / animation
```

> **Key constraint:** The LLM suggests; the engine decides.  
> The Java bridge is the only component that speaks HTTP. Lua talks to the bridge via a local queue or shared field — never to the network directly.

---

## Layer Separation

### Engine Layer (Lua — no LLM)
Owns everything physical:
- Movement & pathfinding
- Combat (attack, flee, guard)
- Follow distance logic
- Inventory & looting tasks
- Animations
- State machine transitions

### LLM Layer (Java Bridge → Player2)
Owns everything social:
- Dialogue generation
- Emotional state (fear, trust, fatigue)
- Personality expression
- Memory summarisation
- Relationship evolution

The LLM output is always a small JSON object:
```json
{
  "dialogue": "We should leave.",
  "intent": "avoid_area",
  "emotion": "fearful"
}
```
Lua reads `intent` and maps it to an engine-level behavior. `dialogue` is displayed as a speech bubble. `emotion` adjusts the companion's animation blend.

---

## Player2 API Integration

The mod communicates with the **Player2 local API** (`http://127.0.0.1:4315`) — an OpenAI-compatible endpoint that proxies to whichever LLM the player has configured in the Player2 app.

### Port discovery
The actual port is read from:
```
%APPDATA%/game.player2.client/api.port
```
If the file is absent, the app is not running. The Java bridge should check this on startup and show an in-game warning if Player2 is not available.

### Key endpoint
```
POST http://127.0.0.1:<port>/v1/chat/completions
Header: player2-game-key: <Game Client Id>
```
Request body follows the standard OpenAI chat-completion format (see `player2-api-doc.json`).

### Companion prompt template
```
You are a survivor in a zombie apocalypse.

Personality: {traits}
Current state: time={time}, weather={weather}, hunger={hunger}, fear={fear}
Zombies nearby: {zombies_nearby}
Location: {location}
Player health: {player_health}
Relationship — trust: {trust}, fear_of_player: {fear_of_player}
Recent events: {recent_events}

Respond naturally. Keep it short (1–2 sentences max).
Always respond in {language}. Do not switch languages mid-response.
Output JSON: { "dialogue": "...", "intent": "...", "emotion": "..." }
```

### Rate limiting
LLM calls are **event-driven**, not on a timer tick:
- Every 15–30 seconds during normal play (ambient chatter)
- On significant events: horde spotted, player hurt, new location, loot found
- Never during active combat (pre-generated combat barks instead)

---

## Core Systems

### 1. Follow System

Engine-only. No LLM.

**States:**

| State | Trigger |
|---|---|
| `IDLE` | Within follow distance, no threat |
| `FOLLOW` | Player moves beyond follow distance |
| `WAIT` | Player is looting / in safe zone |
| `PANIC` | Large horde, health low |
| `COMBAT` | 1–3 zombies nearby, health ok |
| `LOOT` | Idle + lootable container nearby |
| `SLEEP` | Fatigue high, safe location |
| `EAT` | Hunger critical, food in inventory |

Recovery: if companion is stuck for >5s, teleport to last known player tile.

---

### 2. Context Collection

A snapshot of game state sent to Player2 with each LLM request:

```json
{
  "time": "night",
  "weather": "storm",
  "hunger": 0.8,
  "fear": 0.6,
  "fatigue": 0.4,
  "health": 0.9,
  "zombies_nearby": 12,
  "location": "Riverside",
  "player_health": 0.3,
  "relationship": 72,
  "recent_events": [
    "player_saved_companion",
    "escaped_horde"
  ]
}
```

Collected in Lua, serialised to JSON, passed to the Java bridge, attached to the LLM prompt.

---

### 3. Dialogue System

Speech bubbles displayed above the companion's head. Four categories:

| Type | Example |
|---|---|
| Ambient | *"Storm is getting worse."* |
| Emotional | *"I don't like this place."* |
| Relationship | *"You saved my life back there."* |
| Tactical | *"Too many zombies ahead."* |
| Reactive | *"Did you hear that?"* |

Cooldown: minimum 20s between voiced lines. Combat barks are from a static pool (no LLM) to avoid latency during fights.

---

### 4. Memory System

**Short-term memory** — recent context kept in RAM, lasts minutes. Used for dialogue continuity and immediate behavior.

**Long-term memory** — important events persisted to disk (and optionally to Player2 Game Data storage). Used for personality shaping, trust, and relationship arcs.

Memory entry structure:
```json
{
  "type": "player_saved_me",
  "importance": 0.9,
  "timestamp": 1716000000,
  "summary": "Player protected me during a horde attack at Riverside"
}
```

Tracked events:
- Player helped / abandoned companion
- Near-death experience
- Dangerous location visited
- Food or supplies found
- Betrayal
- Favorite safe house established

The 5 highest-importance long-term memories are injected into every LLM prompt.

---

### 5. Combat System (MVP)

Engine-only. No real-time LLM.

Companion will:
- Attack zombies within melee range (1–3 max)
- Flee to player when health < 30% or threat count > 4
- Occasionally step in front of player when player health is low
- Never engage a large horde alone

Combat barks are pre-written strings chosen from a table — no API call during combat.

---

### 6. Personality & Traits

Each companion has a personality defined at spawn:

```lua
{
  name       = "Maya",
  traits     = { "cautious", "loyal", "emotionally_exhausted" },
  trust      = 50,   -- 0-100
  fear       = 20,   -- 0-100, fear of the player
  morale     = 60,   -- 0-100
}
```

Traits are injected into the system prompt. Trust and morale shift based on events (player shares food → +trust, player abandons companion → -trust, -morale).

---

### 7. Localisation

The companion speaks the player's language. Six locales are supported out of the box:

| Code | Language |
|---|---|
| `en-US` | English (default) |
| `pt-BR` | Brazilian Portuguese |
| `es` | Spanish |
| `ja` | Japanese |
| `zh` | Chinese (Simplified) |
| `ru` | Russian |

#### How it works

**LLM dialogue** — the active locale code is injected into every prompt (`Always respond in {language}`). The LLM generates the `dialogue` field in that language automatically. No translation pipeline needed.

**Static combat barks** — because LLM calls are skipped during combat, barks are pre-written strings stored in locale files:
```
media/lua/shared/ZomboidAI/locale/
├── en-US.lua
├── pt-BR.lua
├── es.lua
├── ja.lua
├── zh.lua
└── ru.lua
```
Each file exports a flat table of bark keys → translated strings:
```lua
-- pt-BR.lua
return {
    BARK_ATTACK   = "Fica longe de mim!",
    BARK_FLEE     = "Preciso sair daqui!",
    BARK_LOW_HP   = "Estou mal...",
    BARK_LOOT     = "Achei alguma coisa.",
}
```

**Memory summaries** — long-term memories are always stored internally in English regardless of locale. This keeps saved data consistent and prevents mixed-language memory files across sessions. The LLM receives the English summary and re-expresses it in the active locale when generating dialogue.

**Locale detection** — the active locale is read from the PZ `getTexts():getLocale()` API at startup. The player can also override it manually in the sandbox options. If the detected locale is not in the supported list, the mod falls back to `en-US`.

---

## Configuration (Player Options)

Accessible via in-game sandbox options:

| Option | Default | Description |
|---|---|---|
| `CompanionCount` | 1 | Number of companions (1–3) |
| `DialogueCooldown` | 20s | Minimum time between spoken lines |
| `CombatAssist` | true | Companion helps in combat |
| `LootAssist` | true | Companion loots nearby containers |
| `LLMEnabled` | true | Disable to use static dialogue only |
| `Player2Port` | 4315 | Override if port discovery fails |
| `Language` | auto | Force a locale (`en-US`, `pt-BR`, `es`, `ja`, `zh`, `ru`). `auto` uses the PZ locale. |

---

## Development Phases

| Phase | Focus | Key Deliverables |
|---|---|---|
| **1 — Base Modding** | Foundation | Mod structure, NPC spawning, follow system, debug mode |
| **2 — Backend Integration** | Communication | Java bridge, HTTP client, JSON parsing, port discovery |
| **3 — Dialogue MVP** | Basic interaction | Context collection, LLM call, chat bubbles, cooldown |
| **4 — Personality + Memory** | Behavioral depth | Trait system, emotional model, short + long-term memory |
| **5 — Gameplay Systems** | Survival assistance | Loot helper, combat support, guard mode, task system |
| **6 — Advanced Immersion** | Deep simulation | Trust arcs, trauma/stress, dynamic emotional reactions |

---

## File Structure

```
zomboid-ai/
├── mod.info
├── media/
│   ├── lua/
│   │   ├── client/ZomboidAI/
│   │   │   └── CompanionManager.lua    — tick loop, companion registry
│   │   ├── server/ZomboidAI/
│   │   │   └── CompanionSpawner.lua    — spawn NPCs on request
│   │   └── shared/ZomboidAI/
│   │       ├── AICompanion.lua         — companion instance + FSM wiring
│   │       ├── AIStateMachine.lua      — generic FSM
│   │       ├── AIConstants.lua         — tuning values
│   │       ├── ZomboidAIUtil.lua       — shared helpers
│   │       ├── locale/
│   │       │   ├── en-US.lua           — combat barks (English)
│   │       │   ├── pt-BR.lua           — combat barks (Brazilian Portuguese)
│   │       │   ├── es.lua              — combat barks (Spanish)
│   │       │   ├── ja.lua              — combat barks (Japanese)
│   │       │   ├── zh.lua              — combat barks (Chinese Simplified)
│   │       │   └── ru.lua              — combat barks (Russian)
│   │       └── States/
│   │           ├── IdleState.lua
│   │           ├── FollowState.lua
│   │           ├── AttackState.lua
│   │           └── FleeState.lua
│   └── java/                           — Java bridge (Phase 2)
│       └── ZomboidAIBridge.java
├── docs/
│   ├── DESIGN.md                       ← this file
│   └── player2-api-doc.json            — Player2 API reference
└── README.md
```

---

## Java Bridge (Phase 2 — stub)

The bridge is a lightweight Java class loaded by PZ's class loader. Its only job:

1. Read the Player2 port from `%APPDATA%/game.player2.client/api.port`
2. Accept a JSON context payload from Lua via a static method
3. POST to `http://127.0.0.1:<port>/v1/chat/completions` with the `player2-game-key` header
4. Return the response JSON to Lua as a string

Lua then parses the string, extracts `dialogue` / `intent` / `emotion`, and feeds them into the engine.

```java
// Rough interface (Phase 2 implementation TBD)
public class ZomboidAIBridge {
    public static String sendContext(String contextJson) { ... }
}
```
