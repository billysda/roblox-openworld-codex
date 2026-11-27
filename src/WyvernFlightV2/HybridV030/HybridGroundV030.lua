-- HybridGroundV030: only the physical authority switch and native ground drive.
-- Use ONLY with the verified Config A rig from the isolated Humanoid experiment.
-- Never creates, resizes, relocates or welds parts. Studio Edit owns geometry.
local Hybrid = {}
Hybrid.__index = Hybrid

local function horizontal(v)
    return Vector3.new(v.X, 0, v.Z)
end
local function headingOf(cf)
    local f = horizontal(cf.LookVector)
    assert(f.Magnitude > 0.001, "Cannot determine wyvern heading")
    return math.atan2(-f.X, -f.Z)
end

function Hybrid.new(model, root, lv, ao, groundSensor)
    assert(model.Name == "wyvernfbx" and model.Parent == workspace, "Only the canonical Gran Wyvern")
    local self = setmetatable({}, Hybrid)
    self.model = model
    self.root = root
    self.lv = lv
    self.ao = ao
    self.sensor = groundSensor
    self.hum = assert(model:FindFirstChildOfClass("Humanoid"), "Missing verified Config A Humanoid")
    self.hrp = assert(model:FindFirstChild("HumanoidRootPart"), "Missing verified Config A HRP")
    assert(self.hrp:IsA("BasePart") and self.hrp.CanCollide, "HRP must be physical")
    assert(not root.CanCollide, "DT_Root must not collide")
    assert(self.hrp.AssemblyRootPart == root.AssemblyRootPart, "HRP and DT_Root not joined")
    assert(self.hum.RootPart == self.hrp, "Humanoid does not recognize HRP")
    assert(self.hum.RigType == Enum.HumanoidRigType.R15, "Config A requires R15")
    assert(not self.hum.AutomaticScalingEnabled, "AutomaticScalingEnabled must be false")
    assert(not self.hum.RequiresNeck, "Custom rig requires RequiresNeck=false")
    assert(self.hum.Health > 0, "Humanoid is dead")
    assert(self.hum.EvaluateStateMachine == false, "Save Humanoid inactive in Edit")
    assert(self.hum.HipHeight > 0, "Configure HipHeight in Properties")
    local facing = self.hrp.CFrame.LookVector:Dot(root.CFrame.LookVector)
    assert(facing > 0.999, "HRP heading must match approved DT_Root")
    assert(self.hum:FindFirstChildOfClass("Animator"), "Move the existing Animator to Humanoid in Edit")
    local animators = 0
    for _, d in ipairs(model:GetDescendants()) do
        if d:IsA("Animator") then animators += 1 end
        if d:IsA("BasePart") then
            assert(d == self.hrp or not d.CanCollide, "Unexpected solid rig part: "..d:GetFullName())
        end
    end
    assert(animators == 1, "Exactly one Animator is required")
    assert(not model:FindFirstChildOfClass("AnimationController"), "Remove empty AnimationController after migration")
    -- Do not change HipHeight, Size, Shape, CFrame, welds or physical properties.
    self.localHrpOffset = root.CFrame:PointToObjectSpace(self.hrp.Position)
    self.ground = false
    self.yaw = headingOf(root.CFrame)
    self.wasRunning = false
    return self
end

function Hybrid:GetRestRootHeight()
    -- R15: center height = half HRP height + HipHeight.
    -- Translate to the approved DT_Root frame for landing detection.
    return self.hum.HipHeight + self.hrp.Size.Y * 0.5 - self.localHrpOffset.Y
end

function Hybrid:DisableAll()
    self.hum:Move(Vector3.zero, false)
    self.hum.EvaluateStateMachine = false
    self.lv.Enabled = false
    self.ao.Enabled = false
    self.sensor:DisableSupport()
    self.ground = false
    self.root:SetAttribute("Wyvern_PhysicsAuthority", "NONE")
end

function Hybrid:EnterGround()
    if self.ground then return end
    -- Before handing control to native physics, disable EVERY custom force.
    self.lv.Enabled = false
    self.ao.Enabled = false
    self.sensor:DisableSupport()
    self.hum:Move(Vector3.zero, false)
    self.hum.Jump = false
    self.hum.AutoRotate = true
    self.hum:SetStateEnabled(Enum.HumanoidStateType.Jumping, false)
    self.hum:SetStateEnabled(Enum.HumanoidStateType.Climbing, false)
    self.hum:SetStateEnabled(Enum.HumanoidStateType.Seated, false)
    self.hum.EvaluateStateMachine = true
    self.hum:ChangeState(Enum.HumanoidStateType.Running)
    self.yaw = headingOf(self.root.CFrame)
    self.wasRunning = false
    self.ground = true
    self.root:SetAttribute("Wyvern_PhysicsAuthority", "HUMANOID")
end

function Hybrid:EnterAir(velocity, orientation)
    -- No jump or extra impulse from Humanoid; use original flight actuators.
    self.hum:Move(Vector3.zero, false)
    self.hum.Jump = false
    self.hum.EvaluateStateMachine = false
    self.sensor:DisableSupport()
    self.lv.VectorVelocity = velocity
    self.ao.CFrame = orientation
    self.ao.Enabled = true
    self.lv.Enabled = true
    self.ground = false
    self.root:SetAttribute("Wyvern_PhysicsAuthority", "FLIGHT")
end

function Hybrid:Step(dt, inputs, runSpeed, sprintSpeed, turnRate)
    assert(self.ground and self.hum.EvaluateStateMachine, "Ground authority not active")
    assert(not self.lv.Enabled and not self.ao.Enabled, "Conflicting air actuators")
    -- Native AutoRotate follows movement. A/D steers the desired heading.
    -- Stationary pivot is intentionally deferred: no second orientation force.
    local turn = math.clamp(inputs.turn or 0, -1, 1)
    self.yaw = (self.yaw - turn * turnRate * dt) % (2 * math.pi)
    local dir = CFrame.fromEulerAnglesYXZ(0, self.yaw, 0).LookVector
    local walking = inputs.forward > 0.15
    self.hum.WalkSpeed = inputs.boost and sprintSpeed or runSpeed
    self.hum:Move(walking and dir or Vector3.zero, false)
    local speed = horizontal(self.root.AssemblyLinearVelocity).Magnitude
    local state = self.hum:GetState()
    if self.hum.FloorMaterial == Enum.Material.Air and state == Enum.HumanoidStateType.Freefall then
        return "GROUND_RECOVERY", speed
    end
    self.wasRunning = speed > (self.wasRunning and 1.0 or 2.0)
    return self.wasRunning and "GROUNDED_RUN" or "GROUNDED_IDLE", speed
end

function Hybrid:GetTakeoffSeed()
    -- Seed from actual body heading, not mouse-camera orbit or stale air cruise.
    local yaw = headingOf(self.root.CFrame)
    local dir = CFrame.fromEulerAnglesYXZ(0, yaw, 0).LookVector
    return yaw, dir, horizontal(self.root.AssemblyLinearVelocity).Magnitude
end

return Hybrid
