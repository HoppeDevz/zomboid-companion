require("ZomboidAI/AIConstants")

AICompanion = {}
AICompanion.__index = AICompanion

function AICompanion.new(params)
    local self    = setmetatable({}, AICompanion)
    self.name     = params.name    or "Maya"
    self.isFemale = params.isFemale ~= false
    self.outfit   = params.outfit  or nil
    self.traits   = params.traits  or {"cautious", "loyal"}
    self.trust    = params.trust   or 50
    self.fear     = params.fear    or 20
    self.morale   = params.morale  or 60

    -- Runtime state (not persisted)
    self.isoPlayer     = nil
    self.isForcedMove  = false
    self.stuckCalls    = 0
    self.lastX         = nil
    self.lastY         = nil

    -- Cross-tick memory table passed to WorldContext.collect each update
    self.memory        = { trust = self.trust }
    return self
end

return AICompanion
