ZomboidAI = ZomboidAI or {}
ZomboidAI.Constants = {
    -- Follow / movement
    FOLLOW_DISTANCE   = 4,   -- tiles; within this radius the NPC stays put
    RUN_DISTANCE      = 10,  -- tiles; beyond this the NPC runs instead of walks
    STUCK_CALLS       = 5,   -- ticks with no position change before safety teleport
    UPDATE_TICKS      = 30,  -- ticks between FSM updates (~1 s at 30 TPS)
    SPAWN_DELAY_TICKS = 60,  -- ticks to wait after OnGameStart before spawning

    -- FSM thresholds
    COMBAT_ENGAGE_RANGE = 5, -- tiles; enter COMBAT only when a zombie is this close
}
