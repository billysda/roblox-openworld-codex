-- WyvernBootstrap.server.lua
-- Inicializa Gran Wyvern V040 (Entidad fisica ligera replicada + Config A [Server] o Config B [ClientDelegated]).

local PhysicsService = game:GetService("PhysicsService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local wyvV040 = ReplicatedStorage:WaitForChild("WyvernV040", 15)
assert(wyvV040, "[WyvernV040 Server] Falta ReplicatedStorage.WyvernV040")

local Config = require(wyvV040:WaitForChild("Config"):WaitForChild("WyvernV040Config"))
local DragonAttributes = require(wyvV040:WaitForChild("Shared"):WaitForChild("DragonAttributes"))
local DragonController = require(wyvV040:WaitForChild("Shared"):WaitForChild("Motion"):WaitForChild("DragonController"))
local GroundLocomotion = require(wyvV040:WaitForChild("Shared"):WaitForChild("Motion"):WaitForChild("GroundLocomotion"))
local MountAuthority = require(script.Parent:WaitForChild("MountAuthority"))
local ServerSanityValidator = require(script.Parent:WaitForChild("ServerSanityValidator"))

local oldSSS = ServerScriptService:FindFirstChild("WyvernFlightV2")
if oldSSS then
	for _, name in ipairs({"FlightController", "FlightAnimationServerV022"}) do
		local s = oldSSS:FindFirstChild(name)
		if s and s:IsA("BaseScript") and s.Enabled then
			warn("[WyvernV040] Deshabilitando script V032 activo: " .. s:GetFullName())
			s.Enabled = false
		end
	end
end

local function ensureCollisionGroups()
	local registered = {}
	for _, g in ipairs(PhysicsService:GetRegisteredCollisionGroups()) do
		registered[g.name] = true
	end
	if not registered[Config.CollisionGroupDragon] then
		PhysicsService:RegisterCollisionGroup(Config.CollisionGroupDragon)
	end
	if not registered[Config.CollisionGroupRider] then
		PhysicsService:RegisterCollisionGroup(Config.CollisionGroupRider)
	end
	PhysicsService:CollisionGroupSetCollidable(Config.CollisionGroupDragon, Config.CollisionGroupRider, false)
	PhysicsService:CollisionGroupSetCollidable(Config.CollisionGroupRider, Config.CollisionGroupRider, false)
end
ensureCollisionGroups()

local function ensureChild(parent, className, name)
	local existing = parent:FindFirstChild(name)
	if existing and existing:IsA(className) then return existing end
	if existing then existing:Destroy() end
	local created = Instance.new(className)
	created.Name = name
	created.Parent = parent
	return created
end

local remotes = ensureChild(wyvV040, "Folder", "Remotes")
local flightInputRemote = ensureChild(remotes, "RemoteEvent", "FlightInput")
local dismountRemote = ensureChild(remotes, "RemoteEvent", "DismountRequest")
local resetRemote = ensureChild(remotes, "RemoteEvent", "ResetCommand")
local clientStateSyncRemote = ensureChild(remotes, "RemoteEvent", "ClientStateSync")

local wyvern = Workspace:WaitForChild(Config.WyvernModelName, 15)
assert(wyvern and wyvern:IsA("Model"), "[WyvernV040] Falta Workspace." .. Config.WyvernModelName)

local hrp = wyvern:WaitForChild("HumanoidRootPart", 10)
local dtRoot = wyvern:WaitForChild("DT_Root", 10)
local dragonHum = wyvern:WaitForChild("Humanoid", 10)
assert(hrp and dtRoot and dragonHum, "[WyvernV040] Faltan HumanoidRootPart, DT_Root o Humanoid en entidad fisica")

wyvern.PrimaryPart = hrp
hrp.Size = Config.ColliderSize
hrp.CanCollide = true
hrp.CanTouch = true
hrp.CanQuery = true
hrp.Massless = false
hrp.RootPriority = 127
hrp.CollisionGroup = Config.CollisionGroupDragon
if Config.ColliderPhysicalProperties then
	local cp = Config.ColliderPhysicalProperties
	hrp.CustomPhysicalProperties = PhysicalProperties.new(cp.Density, cp.Friction, cp.Elasticity, cp.FrictionWeight, cp.ElasticityWeight)
end

dtRoot.CanCollide = false
dtRoot.CanTouch = false
dtRoot.CanQuery = false
dtRoot.Massless = true
dtRoot.Transparency = 1
dtRoot.CollisionGroup = Config.CollisionGroupDragon

local leftoverAnim = dragonHum:FindFirstChildOfClass("Animator")
if leftoverAnim then
	leftoverAnim:Destroy()
end
dragonHum.RigType = Enum.HumanoidRigType.R15
dragonHum.RequiresNeck = false
dragonHum.AutomaticScalingEnabled = false
dragonHum.AutoRotate = false
dragonHum.HipHeight = Config.GroundHipHeight
GroundLocomotion.ApplyHumanoidStatePolicy(dragonHum, Config)

local att = hrp:FindFirstChild("WyvernFlightAttachment")
if not att then
	att = Instance.new("Attachment")
	att.Name = "WyvernFlightAttachment"
	att.Position = Vector3.zero
	att.Parent = hrp
end

local lv = hrp:FindFirstChild("WyvernLinearVelocity") or Instance.new("LinearVelocity")
lv.Name = "WyvernLinearVelocity"
lv.Attachment0 = att
lv.RelativeTo = Enum.ActuatorRelativeTo.World
lv.VelocityConstraintMode = Enum.VelocityConstraintMode.Vector
lv.MaxForce = 1e6
lv.VectorVelocity = Vector3.zero
lv.Enabled = false
lv.Parent = hrp

local vf = hrp:FindFirstChild("WyvernAntiGravityForce") or Instance.new("VectorForce")
vf.Name = "WyvernAntiGravityForce"
vf.Attachment0 = att
vf.RelativeTo = Enum.ActuatorRelativeTo.World
vf.ApplyAtCenterOfMass = true
vf.Force = Vector3.zero
vf.Enabled = false
vf.Parent = hrp

local ao = hrp:FindFirstChild("WyvernAlignOrientation") or Instance.new("AlignOrientation")
ao.Name = "WyvernAlignOrientation"
ao.Attachment0 = att
ao.Mode = Enum.OrientationAlignmentMode.OneAttachment
ao.MaxTorque = 1e6
ao.Responsiveness = 12
ao.RigidityEnabled = false
ao.CFrame = hrp.CFrame.Rotation
ao.Enabled = false
ao.Parent = hrp

local promptAtt = hrp:FindFirstChild("WyvernPromptAttachment") or Instance.new("Attachment")
promptAtt.Name = "WyvernPromptAttachment"
promptAtt.Position = Config.PromptLocalOffsetFromHRP
promptAtt.Parent = hrp

local prompt = promptAtt:FindFirstChild("DT_NeckMountPrompt") or Instance.new("ProximityPrompt")
prompt.Name = "DT_NeckMountPrompt"
prompt.ActionText = "Montar"
prompt.ObjectText = "Gran Wyvern"
prompt.KeyboardKeyCode = Enum.KeyCode.E
prompt.MaxActivationDistance = Config.MountPromptDistance
prompt.HoldDuration = Config.MountPromptHoldSec
prompt.RequiresLineOfSight = false
prompt.Enabled = true
prompt.Parent = promptAtt

local function getAuthorityMode()
	local ov = dtRoot:GetAttribute(DragonAttributes.PhysicsAuthorityMode)
	if ov == "Server" or ov == "ClientDelegated" then
		return ov
	end
	return Config.PhysicsAuthorityMode
end

dtRoot:SetAttribute(DragonAttributes.ArchitectureVersion, "V040")
dtRoot:SetAttribute(DragonAttributes.PhysicsAuthorityMode, getAuthorityMode())
dtRoot:SetAttribute("Rep_MotionState", "GROUNDED_IDLE")
dtRoot:SetAttribute("Rep_FlightState", "IDLE")
dtRoot:SetAttribute("Rep_FlightSpeed", 0)
dtRoot:SetAttribute("Rep_GroundSpeed", 0)
dtRoot:SetAttribute("Rep_FlightRoll", 0)
dtRoot:SetAttribute("Rep_IsBoosting", false)
dtRoot:SetAttribute(DragonAttributes.SyncOwnerUserId, 0)

local mountAuth = MountAuthority.new(Config, DragonAttributes, wyvern, hrp, dtRoot, dragonHum, prompt)
local serverController = DragonController.new(Config, wyvern, hrp, dtRoot, dragonHum, lv, vf, ao, "SERVER_V040")
local validator = ServerSanityValidator.new(Config, DragonAttributes, hrp, dtRoot)

local serverInputs = {
	forward = 0,
	turn = 0,
	vertical = 0,
	boost = false,
	aimTurn = 0,
	aimPitch = 0,
}

local function clearInputs()
	serverInputs.forward = 0
	serverInputs.turn = 0
	serverInputs.vertical = 0
	serverInputs.boost = false
	serverInputs.aimTurn = 0
	serverInputs.aimPitch = 0
end

local function settleGroundedState()
	clearInputs()
	mountAuth:EnforceServerOwnership()
	local yaw = GroundLocomotion.headingFromCFrame(hrp.CFrame)
	hrp.CFrame = CFrame.new(hrp.Position) * CFrame.fromEulerAnglesYXZ(0, yaw, 0)
	hrp.AssemblyLinearVelocity = Vector3.new(0, math.min(0, hrp.AssemblyLinearVelocity.Y), 0)
	hrp.AssemblyAngularVelocity = Vector3.zero
	serverController:ParkOnGround(yaw)
	dtRoot:SetAttribute("Rep_MotionState", "GROUNDED_IDLE")
	dtRoot:SetAttribute("Rep_FlightState", "IDLE")
	dtRoot:SetAttribute("Rep_FlightSpeed", 0)
	dtRoot:SetAttribute("Rep_GroundSpeed", 0)
	dtRoot:SetAttribute("Rep_FlightRoll", 0)
	dtRoot:SetAttribute("Rep_IsBoosting", false)
	validator:ResetBaseline()
end

local function parkEntityGrounded()
	for _, p in ipairs(wyvern:GetDescendants()) do
		if p:IsA("BasePart") then p.Anchored = false end
	end
	settleGroundedState()
end

local function resetToAerialSpawn()
	clearInputs()
	local prevMode = getAuthorityMode()
	local spawnCF = CFrame.lookAt(Config.SpawnPosition, Config.SpawnPosition + Config.SpawnHeading)
	validator:GrantTeleportGrace(1.5)
	mountAuth:EnforceServerOwnership()
	serverController.ground:Exit()
	serverController.flight:DisableAirActuators()
	ao.Enabled = false
	hrp.Anchored = true
	hrp.CFrame = spawnCF
	hrp.AssemblyLinearVelocity = Config.SpawnHeading * Config.CruiseSpeed
	hrp.AssemblyAngularVelocity = Vector3.zero
	task.wait(0.05)
	hrp.CFrame = spawnCF
	validator:GrantTeleportGrace(1.5)
	hrp.Anchored = false

	local yaw = math.atan2(-Config.SpawnHeading.X, -Config.SpawnHeading.Z)
	serverController:EnterAirMode(yaw, Config.SpawnHeading, Config.CruiseSpeed, false)
	dtRoot:SetAttribute("Rep_MotionState", "FLIGHT")
	dtRoot:SetAttribute("Rep_FlightState", "CRUISE")
	dtRoot:SetAttribute("Rep_FlightSpeed", Config.CruiseSpeed)
	dtRoot:SetAttribute("Wyvern_ServerResetCF", spawnCF)
	local seq = (tonumber(dtRoot:GetAttribute("Wyvern_ServerResetSeq")) or 0) + 1
	dtRoot:SetAttribute("Wyvern_ServerResetSeq", seq)

	if prevMode == "ClientDelegated" and mountAuth:IsMounted() then
		task.wait(0.10)
		if mountAuth:IsMounted() and getAuthorityMode() == "ClientDelegated" then
			serverController.ground:Exit()
			serverController.flight:DisableAirActuators()
			ao.Enabled = false
			dtRoot:SetAttribute(DragonAttributes.PhysicsAuthority, "CLIENT_DELEGATED")
			validator:GrantTeleportGrace(1.0)
			mountAuth:ApplyConfiguredOwnership()
		end
	end
end

mountAuth.callbacks.OnMounted = function(player, char, _sid)
	clearInputs()
	serverController:SetRiderExcluded(char)
	serverController:NotifyMounted(Workspace:GetServerTimeNow())

	if getAuthorityMode() == "ClientDelegated" then
		serverController.ground:Exit()
		serverController.flight:DisableAirActuators()
		ao.Enabled = false
		dtRoot:SetAttribute(DragonAttributes.PhysicsAuthority, "CLIENT_DELEGATED")
		dtRoot:SetAttribute(DragonAttributes.SyncOwnerUserId, player.UserId)
		validator:ResetBaseline()
		validator:GrantTeleportGrace(0.5)
	else
		dtRoot:SetAttribute(DragonAttributes.PhysicsAuthority, "SERVER_V040")
		dtRoot:SetAttribute(DragonAttributes.SyncOwnerUserId, 0)
	end
end

mountAuth.callbacks.OnDismounted = function(_reason, _prevRider)
	serverController:SetRiderExcluded(nil)
	dtRoot:SetAttribute(DragonAttributes.SyncOwnerUserId, 0)
	settleGroundedState()
end

dtRoot:GetAttributeChangedSignal(DragonAttributes.PhysicsAuthorityMode):Connect(function()
	Config.PhysicsAuthorityMode = getAuthorityMode()
	if not mountAuth:IsMounted() then
		parkEntityGrounded()
	end
end)

prompt.Triggered:Connect(function(player)
	Config.PhysicsAuthorityMode = getAuthorityMode()
	mountAuth:Mount(player)
end)

flightInputRemote.OnServerEvent:Connect(function(player, packet)
	if not mountAuth:IsMounted() or player ~= mountAuth.activeRider then return end
	if type(packet) ~= "table" or tonumber(packet.sessionId) ~= mountAuth.activeSessionId then return end
	if getAuthorityMode() ~= "Server" then return end

	serverInputs.forward = math.clamp(tonumber(packet.forward) or 0, -1, 1)
	serverInputs.turn = math.clamp(tonumber(packet.turn) or 0, -1, 1)
	serverInputs.vertical = math.clamp(tonumber(packet.vertical) or 0, -1, 1)
	serverInputs.boost = (packet.boost == true)
	serverInputs.aimTurn = math.clamp(tonumber(packet.aimTurn) or 0, -1, 1)
	serverInputs.aimPitch = math.clamp(tonumber(packet.aimPitch) or 0, -1, 1)
end)

clientStateSyncRemote.OnServerEvent:Connect(function(player, packet)
	if not mountAuth:IsMounted() or player ~= mountAuth.activeRider then return end
	if type(packet) ~= "table" or tonumber(packet.sessionId) ~= mountAuth.activeSessionId then return end
	if getAuthorityMode() ~= "ClientDelegated" then return end
	validator:AcceptClientStateSync(player, packet)
end)

dismountRemote.OnServerEvent:Connect(function(player, packet)
	if not mountAuth:IsMounted() or player ~= mountAuth.activeRider then return end
	if type(packet) ~= "table" or tonumber(packet.sessionId) ~= mountAuth.activeSessionId then return end

	local curMotion = (getAuthorityMode() == "ClientDelegated")
		and tostring(dtRoot:GetAttribute("Rep_MotionState") or "GROUNDED_IDLE")
		or serverController.motionState
	local okSafe, safeCF, errReason = mountAuth:CanSafelyDismountOnGround(curMotion)
	if not okSafe then
		dismountRemote:FireClient(player, { accepted = false, reason = errReason or "AIRBORNE" })
		return
	end
	mountAuth:Dismount("player_requested_x", false, safeCF)
	if player.Parent then
		dismountRemote:FireClient(player, { accepted = true, reason = "DISMOUNTED" })
	end
end)

resetRemote.OnServerEvent:Connect(function(player, packet)
	if not mountAuth:IsMounted() or player ~= mountAuth.activeRider then return end
	if type(packet) ~= "table" or tonumber(packet.sessionId) ~= mountAuth.activeSessionId then return end
	resetToAerialSpawn()
end)

Players.PlayerRemoving:Connect(function(player)
	mountAuth:ClearCooldown(player)
	if mountAuth.activeRider == player then
		mountAuth:Dismount("player_removing", true)
	end
end)

local testOverridesActive = false
local function applyTestOverrides()
	local ovF = dtRoot:GetAttribute("Wyvern_TestInputForward")
	local ovT = dtRoot:GetAttribute("Wyvern_TestInputTurn")
	local ovV = dtRoot:GetAttribute("Wyvern_TestInputVertical")
	local ovB = dtRoot:GetAttribute("Wyvern_TestInputBoost")
	if ovF ~= nil or ovT ~= nil or ovV ~= nil or ovB ~= nil then
		testOverridesActive = true
		serverInputs.forward = tonumber(ovF) or 0
		serverInputs.turn = tonumber(ovT) or 0
		serverInputs.vertical = tonumber(ovV) or 0
		serverInputs.boost = (ovB == true)
	elseif testOverridesActive then
		testOverridesActive = false
		clearInputs()
	end
end

local hbConn
hbConn = RunService.Heartbeat:Connect(function(dt)
	if not wyvern:IsDescendantOf(Workspace) or not hrp:IsDescendantOf(wyvern) then
		if mountAuth:IsMounted() then
			mountAuth:Dismount("wyvern_missing", true)
		end
		if hbConn then hbConn:Disconnect(); hbConn = nil end
		return
	end

	dt = math.clamp(dt, 0.001, 0.1)
	local mode = getAuthorityMode()

	local forcedMountTest = dtRoot:GetAttribute("Wyvern_TestMountPlayerId")
	if type(forcedMountTest) == "number" and forcedMountTest > 0 then
		dtRoot:SetAttribute("Wyvern_TestMountPlayerId", nil)
		local p = Players:GetPlayerByUserId(forcedMountTest)
		if p then mountAuth:Mount(p) end
	end
	if dtRoot:GetAttribute("Wyvern_TestDismount") == true then
		dtRoot:SetAttribute("Wyvern_TestDismount", nil)
		mountAuth:Dismount("test_dismount", false)
	end

	if mode == "ClientDelegated" and mountAuth:IsMounted() then
		validator:StepHeartbeat(dt)
		return
	end

	applyTestOverrides()
	local canTakeoff = mountAuth:IsMounted() or (dtRoot:GetAttribute("Wyvern_TestInputVertical") ~= nil)
	serverController:Step(dt, serverInputs, canTakeoff)

	dtRoot:SetAttribute("Rep_MotionState", serverController.motionState)
	dtRoot:SetAttribute("Rep_FlightState", dtRoot:GetAttribute(DragonAttributes.FlightState) or "IDLE")
	dtRoot:SetAttribute("Rep_FlightSpeed", dtRoot:GetAttribute(DragonAttributes.FlightSpeed) or 0)
	dtRoot:SetAttribute("Rep_GroundSpeed", serverController.groundSpeed)
	dtRoot:SetAttribute("Rep_FlightRoll", dtRoot:GetAttribute(DragonAttributes.FlightRoll) or 0)
	dtRoot:SetAttribute("Rep_HeadingDelta", dtRoot:GetAttribute(DragonAttributes.FlightHeadingDeltaPerSecond) or 0)
	dtRoot:SetAttribute("Rep_IsBoosting", dtRoot:GetAttribute(DragonAttributes.FlightIsBoosting) == true)
	dtRoot:SetAttribute("Rep_BoostImpulseTick", dtRoot:GetAttribute(DragonAttributes.FlightBoostImpulseTick) or 0)
end)

task.spawn(function()
	task.wait(0.2)
	parkEntityGrounded()
	print(string.format("[WyvernV040] Bootstrap listo en suelo. Modo autoridad=%s", getAuthorityMode()))
end)
