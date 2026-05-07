ZomboidAI = ZomboidAI or {}
ZomboidAI.Constants = {
    FOLLOW_DISTANCE   = 4,   -- tiles; within this radius the NPC stays put
    RUN_DISTANCE      = 10,  -- tiles; beyond this the NPC runs instead of walks
    STUCK_CALLS       = 5,   -- updateFollow calls with no position change before safety teleport (~5s)
    UPDATE_TICKS      = 30,  -- ticks between each follow recalculation
    SPAWN_DELAY_TICKS = 60,  -- ticks to wait after OnGameStart before spawning
}
