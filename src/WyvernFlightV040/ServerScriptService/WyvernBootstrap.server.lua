-- WyvernBootstrap.server.lua
-- V044: Motor compartido multi-variante (Tierra, Oscuro, etc.).
-- Cada instancia de dragon en Workspace posee su propio estado, autoridad de montura, controlador fisico,
-- validador Config B y propietario de red sin duplicar scripts ni compartir estado mutable.

local HttpService = game:GetService("HttpService")
local PhysicsService = game:GetService("PhysicsService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local Workspace = game:GetService("Workspace")

local wyvV040 = ReplicatedStorage:WaitForChild("WyvernV040", 15)
assert(wyvV040, "[WyvernV040 Server] Falta ReplicatedStorage.WyvernV040")

local BaseConfig = require(wyvV040:WaitForChild("Config"):WaitForChild("WyvernV040Config"))
local DragonProfiles = require(wyvV040:WaitForChild("Config"):WaitForChild("DragonProfiles"))
local DragonAttributes = require(wyvV040:WaitForChild("Shared"):WaitForChild("DragonAttributes"))
local DragonController = require(wyvV040:WaitForChild("Shared"):WaitForChild("Motion"):WaitForChild("DragonController"))
local GroundLocomotion = require(wyvV040:WaitForChild("Shared"):WaitForChild("Motion"):WaitForChild("GroundLocomotion"))
local MountAuthority = require(script.Parent:WaitForChild("MountAuthority"))
local ServerSanityValidator = require(script.Parent:WaitForChild("ServerSanityValidator"))
local HabitatService = require(script.Parent:WaitForChild("HabitatService"))
local DragonPopulationService = require(script.Parent:WaitForChild("DragonPopulationService"))
local DragonAutonomy = require(script.Parent:WaitForChild("DragonAutonomy"))

local oldSSS = ServerScriptService:FindFirstChild("WyvernFlightV2")
if oldSSS then
	for _, name in ipairs({ "FlightController", "FlightAnimationServerV022" }) do
		local s = oldSSS:FindFirstChild(name)
		if s and s:IsA("BaseScript") and s.Enabled then
			warn("[WyvernV044] Deshabilitando script V032 activo: " .. s:GetFullName())
			s.Enabled = false
		end
	end
end

local function ensureCollisionGroups()
	local registered = {}
	for _, g in ipairs(PhysicsService:GetRegisteredCollisionGroups()) do
		registered[g.name] = true
	end
	if not registered[BaseConfig.CollisionGroupDragon] then
		PhysicsService:RegisterCollisionGroup(BaseConfig.CollisionGroupDragon)
	end
	if not registered[BaseConfig.CollisionGroupRider] then
		PhysicsService:RegisterCollisionGroup(BaseConfig.CollisionGroupRider)
	end
	PhysicsService:CollisionGroupSetCollidable(BaseConfig.CollisionGroupDragon, BaseConfig.CollisionGroupRider, false)
	PhysicsService:CollisionGroupSetCollidable(BaseConfig.CollisionGroupRider, BaseConfig.CollisionGroupRider, false)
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

local globalSessionSeq = 0
local function allocateGlobalSessionId()
	globalSessionSeq += 1
	return globalSessionSeq
end

local dragonsByModel = {}
local activeRecordByRider = {}

local habitatService = HabitatService.new()
local populationService = DragonPopulationService.new(habitatService)
local autonomyService = DragonAutonomy.new(habitatService)

local function attachDragonEntity(wyvern)
	if dragonsByModel[wyvern] or not wyvern:IsDescendantOf(Workspace) then
		return
	end
	if not DragonProfiles.IsDragonModel(wyvern) then
		return
	end

	local hrp = wyvern:WaitForChild("HumanoidRootPart", 10)
	local dtRoot = wyvern:WaitForChild("DT_Root", 10)
	local dragonHum = wyvern:WaitForChild("Humanoid", 10)
	if not hrp or not dtRoot or not dragonHum then
		warn("[WyvernV044 Server] Modelo omitido por falta de HRP/DT_Root/Humanoid: " .. wyvern.Name)
		return
	end

	local variantId = DragonProfiles.ResolveVariantId(wyvern)
	local cfg = DragonProfiles.GetConfigForVariant(variantId)
	local entityId = wyvern:GetAttribute(DragonAttributes.EntityId)
	if type(entityId) ~= "string" or entityId == "" then
		entityId = string.format("%s_%s", variantId, HttpService:GenerateGUID(false):sub(1, 8))
	end

	wyvern:SetAttribute(DragonAttributes.IsDragon, true)
	wyvern:SetAttribute(DragonAttributes.VariantId, variantId)
	wyvern:SetAttribute(DragonAttributes.EntityId, entityId)
	dtRoot:SetAttribute(DragonAttributes.VariantId, variantId)
	dtRoot:SetAttribute(DragonAttributes.EntityId, entityId)

	local ownershipState = wyvern:GetAttribute(DragonAttributes.OwnershipState)
	if ownershipState ~= "Wild" and ownershipState ~= "Tamed" then
		ownershipState = "Tamed"
	end
	local controlState = wyvern:GetAttribute(DragonAttributes.ControlState) or "Autonomous"
	local ownerUserId = tonumber(wyvern:GetAttribute(DragonAttributes.OwnerUserId)) or 0
	local habitatId = tostring(wyvern:GetAttribute(DragonAttributes.HabitatId) or "")
	wyvern:SetAttribute(DragonAttributes.OwnershipState, ownershipState)
	wyvern:SetAttribute(DragonAttributes.ControlState, controlState)
	wyvern:SetAttribute(DragonAttributes.OwnerUserId, ownerUserId)
	wyvern:SetAttribute(DragonAttributes.HabitatId, habitatId)
	dtRoot:SetAttribute(DragonAttributes.OwnershipState, ownershipState)
	dtRoot:SetAttribute(DragonAttributes.ControlState, controlState)
	dtRoot:SetAttribute(DragonAttributes.OwnerUserId, ownerUserId)
	dtRoot:SetAttribute(DragonAttributes.HabitatId, habitatId)

	wyvern.PrimaryPart = hrp
	hrp.Size = cfg.ColliderSize
	hrp.CanCollide = true
	hrp.CanTouch = true
	hrp.CanQuery = true
	hrp.Massless = false
	hrp.RootPriority = 127
	hrp.CollisionGroup = cfg.CollisionGroupDragon
	if cfg.ColliderPhysicalProperties then
		local cp = cfg.ColliderPhysicalProperties
		hrp.CustomPhysicalProperties = PhysicalProperties.new(cp.Density, cp.Friction, cp.Elasticity, cp.FrictionWeight, cp.ElasticityWeight)
	end

	dtRoot.CanCollide = false
	dtRoot.CanTouch = false
	dtRoot.CanQuery = false
	dtRoot.Massless = true
	dtRoot.Transparency = 1
	dtRoot.CollisionGroup = cfg.CollisionGroupDragon

	local leftoverAnim = dragonHum:FindFirstChildOfClass("Animator")
	if leftoverAnim then
		leftoverAnim:Destroy()
	end
	dragonHum.RigType = Enum.HumanoidRigType.R15
	dragonHum.RequiresNeck = false
	dragonHum.AutomaticScalingEnabled = false
	dragonHum.AutoRotate = false
	dragonHum.HipHeight = cfg.GroundHipHeight
	GroundLocomotion.ApplyHumanoidStatePolicy(dragonHum, cfg)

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
	promptAtt.Position = cfg.PromptLocalOffsetFromHRP
	promptAtt.Parent = hrp

	local prompt = promptAtt:FindFirstChild("DT_NeckMountPrompt") or Instance.new("ProximityPrompt")
	prompt.Name = "DT_NeckMountPrompt"
	prompt.ActionText = "Montar"
	prompt.ObjectText = cfg.DisplayName or "Gran Wyvern"
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.MaxActivationDistance = cfg.MountPromptDistance
	prompt.HoldDuration = cfg.MountPromptHoldSec
	prompt.RequiresLineOfSight = false
	prompt.Enabled = (ownershipState ~= "Wild")
	prompt.Parent = promptAtt

	local function getAuthorityMode()
		local ov = dtRoot:GetAttribute(DragonAttributes.PhysicsAuthorityMode)
		if ov == "Server" or ov == "ClientDelegated" then
			return ov
		end
		return cfg.PhysicsAuthorityMode
	end

	dtRoot:SetAttribute(DragonAttributes.ArchitectureVersion, "V044")
	dtRoot:SetAttribute(DragonAttributes.PhysicsAuthorityMode, getAuthorityMode())
	dtRoot:SetAttribute("Rep_MotionState", "GROUNDED_IDLE")
	dtRoot:SetAttribute("Rep_FlightState", "IDLE")
	dtRoot:SetAttribute("Rep_FlightSpeed", 0)
	dtRoot:SetAttribute("Rep_GroundSpeed", 0)
	dtRoot:SetAttribute("Rep_FlightRoll", 0)
	dtRoot:SetAttribute("Rep_IsBoosting", false)
	dtRoot:SetAttribute(DragonAttributes.SyncOwnerUserId, 0)

	local mountAuth = MountAuthority.new(cfg, DragonAttributes, wyvern, hrp, dtRoot, dragonHum, prompt, allocateGlobalSessionId)
	local serverController = DragonController.new(cfg, wyvern, hrp, dtRoot, dragonHum, lv, vf, ao, "SERVER_V044")
	local validator = ServerSanityValidator.new(cfg, DragonAttributes, hrp, dtRoot)

	local serverInputs = {
		forward = 0,
		turn = 0,
		vertical = 0,
		boost = false,
		aimTurn = 0,
		aimPitch = 0,
	}

	local record = {
		wyvern = wyvern,
		variantId = variantId,
		entityId = entityId,
		cfg = cfg,
		hrp = hrp,
		dtRoot = dtRoot,
		dragonHum = dragonHum,
		mountAuth = mountAuth,
		serverController = serverController,
		validator = validator,
		serverInputs = serverInputs,
		testOverridesActive = false,
		conns = {},
		getAuthorityMode = getAuthorityMode,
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

	function record.resetToAerialSpawn()
		clearInputs()
		local prevMode = getAuthorityMode()
		local spawnCF = CFrame.lookAt(cfg.SpawnPosition, cfg.SpawnPosition + cfg.SpawnHeading)
		validator:GrantTeleportGrace(1.5)
		mountAuth:EnforceServerOwnership()
		serverController.ground:Exit()
		serverController.flight:DisableAirActuators()
		ao.Enabled = false
		hrp.Anchored = true
		hrp.CFrame = spawnCF
		hrp.AssemblyLinearVelocity = cfg.SpawnHeading * cfg.CruiseSpeed
		hrp.AssemblyAngularVelocity = Vector3.zero
		task.wait(0.05)
		hrp.CFrame = spawnCF
		validator:GrantTeleportGrace(1.5)
		hrp.Anchored = false

		local yaw = math.atan2(-cfg.SpawnHeading.X, -cfg.SpawnHeading.Z)
		serverController:EnterAirMode(yaw, cfg.SpawnHeading, cfg.CruiseSpeed, false)
		dtRoot:SetAttribute("Rep_MotionState", "FLIGHT")
		dtRoot:SetAttribute("Rep_FlightState", "CRUISE")
		dtRoot:SetAttribute("Rep_FlightSpeed", cfg.CruiseSpeed)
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
		activeRecordByRider[player] = record
		clearInputs()
		wyvern:SetAttribute(DragonAttributes.ControlState, "Mounted")
		dtRoot:SetAttribute(DragonAttributes.ControlState, "Mounted")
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
			dtRoot:SetAttribute(DragonAttributes.PhysicsAuthority, "SERVER_V044")
			dtRoot:SetAttribute(DragonAttributes.SyncOwnerUserId, 0)
		end
	end

	mountAuth.callbacks.OnDismounted = function(_reason, prevRider)
		if prevRider and activeRecordByRider[prevRider] == record then
			activeRecordByRider[prevRider] = nil
		end
		wyvern:SetAttribute(DragonAttributes.ControlState, "Autonomous")
		dtRoot:SetAttribute(DragonAttributes.ControlState, "Autonomous")
		serverController:SetRiderExcluded(nil)
		dtRoot:SetAttribute(DragonAttributes.SyncOwnerUserId, 0)
		settleGroundedState()
	end

	table.insert(record.conns, dtRoot:GetAttributeChangedSignal(DragonAttributes.PhysicsAuthorityMode):Connect(function()
		if not mountAuth:IsMounted() then
			parkEntityGrounded()
		end
	end))

	table.insert(record.conns, prompt.Triggered:Connect(function(player)
		if wyvern:GetAttribute(DragonAttributes.OwnershipState) == "Wild" then
			return
		end
		if activeRecordByRider[player] and activeRecordByRider[player] ~= record then
			return
		end
		mountAuth:Mount(player)
	end))

	local function applyTestOverrides()
		local ovF = dtRoot:GetAttribute("Wyvern_TestInputForward")
		local ovT = dtRoot:GetAttribute("Wyvern_TestInputTurn")
		local ovV = dtRoot:GetAttribute("Wyvern_TestInputVertical")
		local ovB = dtRoot:GetAttribute("Wyvern_TestInputBoost")
		if ovF ~= nil or ovT ~= nil or ovV ~= nil or ovB ~= nil then
			record.testOverridesActive = true
			serverInputs.forward = tonumber(ovF) or 0
			serverInputs.turn = tonumber(ovT) or 0
			serverInputs.vertical = tonumber(ovV) or 0
			serverInputs.boost = (ovB == true)
		elseif record.testOverridesActive then
			record.testOverridesActive = false
			clearInputs()
		end
	end

	local function cleanupDragon()
		if not dragonsByModel[wyvern] then return end
		dragonsByModel[wyvern] = nil
		autonomyService:Unregister(record)
		if mountAuth:IsMounted() then
			mountAuth:Dismount("wyvern_removed", true)
		end
		for i = #record.conns, 1, -1 do
			local c = record.conns[i]
			record.conns[i] = nil
			if c and c.Connected then c:Disconnect() end
		end
		serverController:Destroy()
	end

	table.insert(record.conns, wyvern.AncestryChanged:Connect(function()
		if not wyvern:IsDescendantOf(Workspace) then
			cleanupDragon()
		end
	end))

	function record.stepPhysics(dt)
		if not wyvern:IsDescendantOf(Workspace) or not hrp:IsDescendantOf(wyvern) then
			cleanupDragon()
			return
		end

		dt = math.clamp(dt, 0.001, 0.1)
		local mode = getAuthorityMode()

		local forcedMountTest = dtRoot:GetAttribute("Wyvern_TestMountPlayerId")
		if type(forcedMountTest) == "number" and forcedMountTest > 0 then
			dtRoot:SetAttribute("Wyvern_TestMountPlayerId", nil)
			if wyvern:GetAttribute(DragonAttributes.OwnershipState) ~= "Wild" then
				local p = Players:GetPlayerByUserId(forcedMountTest)
				if p and (not activeRecordByRider[p] or activeRecordByRider[p] == record) then
					mountAuth:Mount(p)
				end
			end
		end
		if dtRoot:GetAttribute("Wyvern_TestDismount") == true then
			dtRoot:SetAttribute("Wyvern_TestDismount", nil)
			mountAuth:Dismount("test_dismount", false)
		end

		if mode == "ClientDelegated" and mountAuth:IsMounted() then
			validator:StepHeartbeat(dt)
			return
		end

		if not mountAuth:IsMounted() and wyvern:GetAttribute(DragonAttributes.OwnershipState) == "Wild"
			and wyvern:GetAttribute(DragonAttributes.ControlState) == "Autonomous" then
			serverController:StepIntent(dt, record.moveIntent or {})
		else
			applyTestOverrides()
			local canTakeoff = mountAuth:IsMounted() or (dtRoot:GetAttribute("Wyvern_TestInputVertical") ~= nil)
			serverController:Step(dt, serverInputs, canTakeoff)
		end

		dtRoot:SetAttribute("Rep_MotionState", serverController.motionState)
		dtRoot:SetAttribute("Rep_FlightState", dtRoot:GetAttribute(DragonAttributes.FlightState) or "IDLE")
		dtRoot:SetAttribute("Rep_FlightSpeed", dtRoot:GetAttribute(DragonAttributes.FlightSpeed) or 0)
		dtRoot:SetAttribute("Rep_GroundSpeed", serverController.groundSpeed)
		dtRoot:SetAttribute("Rep_FlightRoll", dtRoot:GetAttribute(DragonAttributes.FlightRoll) or 0)
		dtRoot:SetAttribute("Rep_HeadingDelta", dtRoot:GetAttribute(DragonAttributes.FlightHeadingDeltaPerSecond) or 0)
		dtRoot:SetAttribute("Rep_IsBoosting", dtRoot:GetAttribute(DragonAttributes.FlightIsBoosting) == true)
		dtRoot:SetAttribute("Rep_BoostImpulseTick", dtRoot:GetAttribute(DragonAttributes.FlightBoostImpulseTick) or 0)
	end

	dragonsByModel[wyvern] = record
	if ownershipState == "Wild" then
		autonomyService:Register(record)
	end

	if ownershipState == "Wild" then
		parkEntityGrounded()
	else
		task.delay(0.2, function()
			if dragonsByModel[wyvern] == record and not mountAuth:IsMounted() then
				parkEntityGrounded()
			end
		end)
	end
end

local function findAuthorizedDragonRecord(player, packet)
	if type(packet) ~= "table" then return nil end
	local rec = activeRecordByRider[player]
	if not rec then return nil end
	if not rec.mountAuth:IsMounted() or rec.mountAuth.activeRider ~= player then return nil end
	if tonumber(packet.sessionId) ~= rec.mountAuth.activeSessionId then return nil end
	return rec
end

flightInputRemote.OnServerEvent:Connect(function(player, packet)
	local rec = findAuthorizedDragonRecord(player, packet)
	if not rec or rec.getAuthorityMode() ~= "Server" then return end

	local si = rec.serverInputs
	si.forward = math.clamp(tonumber(packet.forward) or 0, -1, 1)
	si.turn = math.clamp(tonumber(packet.turn) or 0, -1, 1)
	si.vertical = math.clamp(tonumber(packet.vertical) or 0, -1, 1)
	si.boost = (packet.boost == true)
	si.aimTurn = math.clamp(tonumber(packet.aimTurn) or 0, -1, 1)
	si.aimPitch = math.clamp(tonumber(packet.aimPitch) or 0, -1, 1)
end)

clientStateSyncRemote.OnServerEvent:Connect(function(player, packet)
	local rec = findAuthorizedDragonRecord(player, packet)
	if not rec or rec.getAuthorityMode() ~= "ClientDelegated" then return end
	rec.validator:AcceptClientStateSync(player, packet)
end)

dismountRemote.OnServerEvent:Connect(function(player, packet)
	local rec = findAuthorizedDragonRecord(player, packet)
	if not rec then return end

	local curMotion = (rec.getAuthorityMode() == "ClientDelegated")
		and tostring(rec.dtRoot:GetAttribute("Rep_MotionState") or "GROUNDED_IDLE")
		or rec.serverController.motionState
	local okSafe, safeCF, errReason = rec.mountAuth:CanSafelyDismountOnGround(curMotion)
	if not okSafe then
		dismountRemote:FireClient(player, { accepted = false, reason = errReason or "AIRBORNE" })
		return
	end
	rec.mountAuth:Dismount("player_requested_x", false, safeCF)
	if player.Parent then
		dismountRemote:FireClient(player, { accepted = true, reason = "DISMOUNTED" })
	end
end)

resetRemote.OnServerEvent:Connect(function(player, packet)
	local rec = findAuthorizedDragonRecord(player, packet)
	if not rec then return end
	rec.resetToAerialSpawn()
end)

Players.PlayerRemoving:Connect(function(player)
	for _, rec in pairs(dragonsByModel) do
		rec.mountAuth:ClearCooldown(player)
	end
	local rec = activeRecordByRider[player]
	if rec then
		rec.mountAuth:Dismount("player_removing", true)
	end
end)

for _, ch in ipairs(Workspace:GetChildren()) do
	if DragonProfiles.IsDragonModel(ch) then
		task.spawn(attachDragonEntity, ch)
	end
end

Workspace.ChildAdded:Connect(function(ch)
	if DragonProfiles.IsDragonModel(ch) then
		task.spawn(attachDragonEntity, ch)
	end
end)

RunService.Heartbeat:Connect(function(dt)
	populationService:Step(os.clock())
	autonomyService:Step(2)
	for _, record in pairs(dragonsByModel) do
		record.stepPhysics(dt)
	end
end)

print("[WyvernV044] Bootstrap multi-variante + V048 Wild Flight listo en servidor.")
