-- Priority-based FSM engine.
-- states: ordered list, index 1 = highest priority.
-- Each tick: walk the list, activate the first state whose canEnter() is true.
-- On state change: call exit() on the old state, enter() on the new one.

local AIStateMachine = {}
AIStateMachine.__index = AIStateMachine

function AIStateMachine.new(states)
    local self      = setmetatable({}, AIStateMachine)
    self.states     = states
    self.current    = nil
    self.stateName  = "none"
    return self
end

function AIStateMachine:update(companion, npc, player, ctx)
    local next = nil
    for _, state in ipairs(self.states) do
        if state:canEnter(ctx) then
            next = state
            break
        end
    end
    if next == nil then return end

    if next ~= self.current then
        if self.current ~= nil then
            self.current:exit(companion, npc, player)
        end
        next:enter(companion, npc, player)
        self.current  = next
        self.stateName = next.name
        print("[ZomboidAI] FSM -> " .. next.name)
    end

    self.current:update(companion, npc, player, ctx)
end

return AIStateMachine
