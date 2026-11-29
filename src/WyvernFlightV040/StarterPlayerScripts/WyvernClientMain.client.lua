-- WyvernClientMain.client.lua
-- Cliente principal V040: coordina replicacion visual, captura de controles y fisica delegada Config B.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local player = Players.LocalPlayer
local playerScripts = player:WaitForChild("PlayerScripts")
local psV2 = playerScripts:FindFirstChild("WyvernFlightV2")
if psV2 then
	for _, nm in ipairs({"Input", "FlightAnimation", "OrganicMotionR42"}) do
		local s = psV2:FindFirstChild(nm)
		if s and s:IsA("BaseScript") and s.Enabled then
			s.Enabled = false
		end
	end
end

local wyvV040 = ReplicatedStorage:WaitForChild("WyvernV040", 15)
assert(wyvV040, "[WyvernV040 Client] Falta ReplicatedStorage.WyvernV040")

local Config = require(wyvV040:WaitForChild("Config"):WaitForChild("WyvernV040Config"))
local DragonAttributes = require(wyvV040.Shared.DragonAttributes)
local DragonController = require(wyvV040.Shared.Motion.DragonController)
local GroundLocomotion = require(wyvV040.Shared.Motion.GroundLocomotion)
local remotes = wyvV040:WaitForChild("Remotes", 15)

local DragonRigReplicator = require(script.Parent:WaitForChild("DragonRigReplicator"))
local WyvernInput = require(script.Parent:WaitForChild("WyvernInput"))

local replicator = DragonRigReplicator.new()
local inputCtrl = WyvernInput.new({
	FlightInput = remotes:WaitForChild("FlightInput"),
	DismountRequest = remotes:WaitForChild("DismountRequest"),
	ResetCommand = remotes:WaitForChild("ResetCommand"),
	ClientStateSync = remotes:WaitForChild("ClientStateSync"),
})

local activePhys = nil
local lastSyncSent = 0
local lastSyncedMotion = ""
local lastResetSeqSeen = 0
local wyvernWatchConns = {}
local observedWyv = nil

local function destroyClientPhysics()
	if not activePhys then return end
	if activePhys.controller then
		activePhys.controller:Destroy()
	end
	for _, inst in ipairs(activePhys.localInstances) do
		if inst then inst:Destroy() end
	end
	activePhys = nil
end

local function createClientPhysics(wyvern, hrp, dtRoot, dragonHum, sid)
	destroyClientPhysics()

	local att = Instance.new("Attachment")
	att.Name = "WyvernClientFlightAttachment"
	att.Parent = hrp

	local lv = Instance.new("LinearVelocity")
	lv.Name = "WyvernClientLinearVelocity"
	lv.Attachment0 = att
	lv.RelativeTo = Enum.ActuatorRelativeTo.World
	lv.VelocityConstraintMode = Enum.VelocityConstraintMode.Vector
	lv.MaxForce = math.max(1, hrp.AssemblyMass) * 1200
	lv.VectorVelocity = Vector3.zero
	lv.Enabled = false
	lv.Parent = hrp

	local vf = Instance.new("VectorForce")
	vf.Name = "WyvernClientAntiGravity"
	vf.Attachment0 = att
	vf.RelativeTo = Enum.ActuatorRelativeTo.World
	vf.ApplyAtCenterOfMass = true
	vf.Force = Vector3.zero
	vf.Enabled = false
	vf.Parent = hrp

	local ao = Instance.new("AlignOrientation")
	ao.Name = "WyvernClientAlignOrientation"
	ao.Attachment0 = att
	ao.Mode = Enum.OrientationAlignmentMode.OneAttachment
	ao.MaxTorque = 1e6
	ao.Responsiveness = 14
	ao.RigidityEnabled = false
	ao.CFrame = hrp.CFrame.Rotation
	ao.Enabled = false
	ao.Parent = hrp

	local ctrl = DragonController.new(Config, wyvern, hrp, dtRoot, dragonHum, lv, vf, ao, "CLIENT_DELEGATED")
	ctrl:SetRiderExcluded(player.Character)
	ctrl:NotifyMounted(Workspace:GetServerTimeNow())

	local repState = tostring(dtRoot:GetAttribute("Rep_MotionState") or "GROUNDED_IDLE")
	if repState == "FLIGHT" or repState == "TAKEOFF" then
		local f = hrp.CFrame.LookVector
		local yaw = math.atan2(-f.X, -f.Z)
		local spd = tonumber(dtRoot:GetAttribute("Rep_FlightSpeed")) or Config.CruiseSpeed
		ctrl:EnterAirMode(yaw, f, spd, false)
	else
		ctrl:ParkOnGround()
	end

	lastSyncedMotion = repState
	lastResetSeqSeen = tonumber(dtRoot:GetAttribute("Wyvern_ServerResetSeq")) or 0
	activePhys = {
		wyvern = wyvern,
		hrp = hrp,
		dtRoot = dtRoot,
		sid = sid,
		controller = ctrl,
		localInstances = { lv, vf, ao, att },
	}
end

local function isLocalAuthorized(dtRoot)
	if not dtRoot or not dtRoot.Parent then return false, 0 end
	if dtRoot:GetAttribute(DragonAttributes.MountState) ~= "MOUNTED" then return false, 0 end
	if dtRoot:GetAttribute(DragonAttributes.RiderUserId) ~= player.UserId then return false, 0 end
	local sid = tonumber(dtRoot:GetAttribute(DragonAttributes.MountSessionId)) or 0
	if sid <= 0 then return false, 0 end
	local ch = player.Character
	local h = ch and ch:FindFirstChildOfClass("Humanoid")
	if not h or h.Health <= 0 then return false, 0 end
	return true, sid
end

local function reconcileClientControl()
	local wyv = Workspace:FindFirstChild(Config.WyvernModelName)
	local dtRoot = wyv and wyv:FindFirstChild("DT_Root")
	local hrp = wyv and wyv:FindFirstChild("HumanoidRootPart")
	local hum = wyv and wyv:FindFirstChildOfClass("Humanoid")

	local auth, sid = isLocalAuthorized(dtRoot)
	if not auth or not hrp or not hum then
		destroyClientPhysics()
		inputCtrl:Exit()
		return
	end

	inputCtrl:Enter(sid, dtRoot)
	local mode = dtRoot:GetAttribute(DragonAttributes.PhysicsAuthorityMode) or Config.PhysicsAuthorityMode
	if mode == "ClientDelegated" then
		if not activePhys or activePhys.sid ~= sid or activePhys.wyvern ~= wyv then
			createClientPhysics(wyv, hrp, dtRoot, hum, sid)
		end
	else
		destroyClientPhysics()
	end
end

local function watchWyvern(wyv)
	if wyv == observedWyv then return end
	for i = #wyvernWatchConns, 1, -1 do
		local c = wyvernWatchConns[i]; wyvernWatchConns[i] = nil
		if c and c.Connected then c:Disconnect() end
	end
	observedWyv = wyv
	if not wyv then
		reconcileClientControl()
		return
	end

	replicator:AttachToDragon(wyv)
	local hum = wyv:WaitForChild("Humanoid", 10)
	if hum and hum:IsA("Humanoid") then
		GroundLocomotion.ApplyHumanoidStatePolicy(hum, Config)
	end
	local dtRoot = wyv:WaitForChild("DT_Root", 10)
	if dtRoot then
		table.insert(wyvernWatchConns, dtRoot:GetAttributeChangedSignal(DragonAttributes.MountState):Connect(reconcileClientControl))
		table.insert(wyvernWatchConns, dtRoot:GetAttributeChangedSignal(DragonAttributes.RiderUserId):Connect(reconcileClientControl))
		table.insert(wyvernWatchConns, dtRoot:GetAttributeChangedSignal(DragonAttributes.MountSessionId):Connect(reconcileClientControl))
		table.insert(wyvernWatchConns, dtRoot:GetAttributeChangedSignal(DragonAttributes.PhysicsAuthorityMode):Connect(reconcileClientControl))
		local function applyServerResetIfPending()
			local seq = tonumber(dtRoot:GetAttribute("Wyvern_ServerResetSeq")) or 0
			if activePhys and seq > lastResetSeqSeen then
				lastResetSeqSeen = seq
				local resetCF = dtRoot:GetAttribute("Wyvern_ServerResetCF")
				if typeof(resetCF) == "CFrame" and activePhys.hrp and activePhys.hrp.Parent then
					activePhys.hrp.CFrame = resetCF
					activePhys.hrp.AssemblyLinearVelocity = Config.SpawnHeading * Config.CruiseSpeed
					activePhys.hrp.AssemblyAngularVelocity = Vector3.zero
				end
				local yaw = math.atan2(-Config.SpawnHeading.X, -Config.SpawnHeading.Z)
				activePhys.controller:EnterAirMode(yaw, Config.SpawnHeading, Config.CruiseSpeed, false)
				lastSyncedMotion = ""
			end
		end
		table.insert(wyvernWatchConns, dtRoot:GetAttributeChangedSignal("Wyvern_ServerResetSeq"):Connect(applyServerResetIfPending))
	end
	table.insert(wyvernWatchConns, wyv.AncestryChanged:Connect(function()
		if not wyv:IsDescendantOf(Workspace) then
			observedWyv = nil
			replicator:DetachDragon(wyv)
			reconcileClientControl()
		end
	end))
	reconcileClientControl()
end

Workspace.ChildAdded:Connect(function(c)
	if c.Name == Config.WyvernModelName then
		watchWyvern(c)
	end
end)

player.CharacterAdded:Connect(function(ch)
	if activePhys and activePhys.controller then
		activePhys.controller:SetRiderExcluded(ch)
	end
	task.defer(reconcileClientControl)
end)

local existingWyv = Workspace:FindFirstChild(Config.WyvernModelName)
if existingWyv then
	watchWyvern(existingWyv)
end

local syncInterval = 1 / Config.ClientSyncHz
RunService.Heartbeat:Connect(function(dt)
	if not activePhys then return end
	local auth, sid = isLocalAuthorized(activePhys.dtRoot)
	if not auth or sid ~= activePhys.sid then
		reconcileClientControl()
		return
	end

	local pendingResetSeq = tonumber(activePhys.dtRoot:GetAttribute("Wyvern_ServerResetSeq")) or 0
	if pendingResetSeq > lastResetSeqSeen then
		lastResetSeqSeen = pendingResetSeq
		local resetCF = activePhys.dtRoot:GetAttribute("Wyvern_ServerResetCF")
		if typeof(resetCF) == "CFrame" and activePhys.hrp and activePhys.hrp.Parent then
			activePhys.hrp.CFrame = resetCF
			activePhys.hrp.AssemblyLinearVelocity = Config.SpawnHeading * Config.CruiseSpeed
			activePhys.hrp.AssemblyAngularVelocity = Vector3.zero
		end
		local yaw = math.atan2(-Config.SpawnHeading.X, -Config.SpawnHeading.Z)
		activePhys.controller:EnterAirMode(yaw, Config.SpawnHeading, Config.CruiseSpeed, false)
		lastSyncedMotion = ""
	end

	activePhys.controller:Step(dt, inputCtrl:GetInputs(), true)

	local now = os.clock()
	local curMotion = activePhys.controller.motionState
	if curMotion ~= lastSyncedMotion or (now - lastSyncSent >= syncInterval) then
		lastSyncSent = now
		lastSyncedMotion = curMotion
		local dtR = activePhys.dtRoot
		remotes.ClientStateSync:FireServer({
			sessionId = sid,
			motionState = curMotion,
			flightState = dtR:GetAttribute(DragonAttributes.FlightState) or "IDLE",
			flightSpeed = dtR:GetAttribute(DragonAttributes.FlightSpeed) or 0,
			groundSpeed = dtR:GetAttribute(DragonAttributes.GroundSpeed) or 0,
			rollDeg = dtR:GetAttribute(DragonAttributes.FlightRoll) or 0,
			pitchDeg = dtR:GetAttribute(DragonAttributes.FlightPitch) or 0,
			headingDeltaPerSec = dtR:GetAttribute(DragonAttributes.FlightHeadingDeltaPerSecond) or 0,
			isBoosting = dtR:GetAttribute(DragonAttributes.FlightIsBoosting) == true,
			boostImpulseTick = dtR:GetAttribute(DragonAttributes.FlightBoostImpulseTick) or 0,
		})
	end
end)

RunService.PreSimulation:Connect(function(dt)
	replicator:StepPreSimulation(dt)
end)

local cullTimer = 0
RunService:BindToRenderStep("WyvernVisualsV040", Enum.RenderPriority.Camera.Value - 1, function(dt)
	cullTimer += dt
	if cullTimer >= 0.25 then
		cullTimer = 0
		replicator:StepCulling()
	end
	replicator:StepRender(dt)
end)

print("[WyvernClientMain V040] Cliente desacoplado listo.")
