-- FlightController.server.lua
-- Controlador Fisico-Arcade de Vuelo e Hibrido Terrestre/Montura del Wyvern (Hybrid Mount V031)
-- Mantiene intactos la fisica de vuelo R4.1/R4.2 y HybridGroundV030 (Config A).
-- Anade gestor autoritativo unico de montura/desmontura sobre DT_NeckSeat + DT_NeckMountPrompt.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local wyvernFlightV2 = ReplicatedStorage:WaitForChild("WyvernFlightV2")
local WyvernFlightConfig = require(wyvernFlightV2:WaitForChild("Config"):WaitForChild("WyvernFlightConfig"))

-- Crear o asegurar carpeta y RemoteEvents sin duplicados
local function ensureChild(parent, className, name)
	local existing = parent:FindFirstChild(name)
	if existing and existing:IsA(className) then
		return existing
	end
	if existing then
		existing:Destroy()
	end
	local created = Instance.new(className)
	created.Name = name
	created.Parent = parent
	return created
end

local remotesFolder = ensureChild(wyvernFlightV2, "Folder", "Remotes")
local flightInputRemote = ensureChild(remotesFolder, "RemoteEvent", "FlightInput")
local resetRemote = ensureChild(remotesFolder, "RemoteEvent", "ResetCommand")
local dismountRemote = ensureChild(remotesFolder, "RemoteEvent", "DismountRequest")

-- Localizar wyvernfbx
local wyvern = Workspace:WaitForChild("wyvernfbx", 15) or Workspace:WaitForChild("DragonTierraRoblox", 15)
if not wyvern then
	warn("[FlightController V2] ERROR: No se encontro wyvernfbx en Workspace.")
	return
end

local dtRoot = wyvern:WaitForChild("DT_Root", 15)
if not dtRoot then
	warn("[FlightController V2] ERROR: No se encontro DT_Root en wyvernfbx.")
	return
end

local seat = wyvern:WaitForChild("DT_NeckSeat", 15)
if not seat or not seat:IsA("Seat") then
	warn("[FlightController V2] ERROR: No se encontro DT_NeckSeat (Seat) en wyvernfbx.")
	return
end

local mountPrompt = seat:FindFirstChild("DT_NeckMountPrompt") or seat:FindFirstChildWhichIsA("ProximityPrompt")
if not mountPrompt or not mountPrompt:IsA("ProximityPrompt") then
	mountPrompt = Instance.new("ProximityPrompt")
	mountPrompt.Name = "DT_NeckMountPrompt"
	mountPrompt.ActionText = "Montar"
	mountPrompt.ObjectText = "Wyvern"
	mountPrompt.KeyboardKeyCode = Enum.KeyCode.E
	mountPrompt.MaxActivationDistance = 14
	mountPrompt.HoldDuration = 0.15
	mountPrompt.RequiresLineOfSight = false
	mountPrompt.Parent = seat
end

-- Politica fisica del Seat: deshabilitado mientras UNMOUNTED (evita bypasseo y SeatPart corrupto)
seat.Disabled = true
seat.CanCollide = false
seat.CanTouch = false
seat.Massless = true

-- =============================================================================
-- 1. ACTUADORES FISICOS LIMPIOS (LINEARVELOCITY + ALIGNORIENTATION)
-- =============================================================================
for _, desc in ipairs(dtRoot:GetDescendants()) do
	if desc:IsA("VectorForce") or desc:IsA("Torque") then
		desc.Enabled = false
	end
end

local rootAttachment = dtRoot:FindFirstChild("WyvernFlightAttachmentV2")
if not rootAttachment then
	rootAttachment = Instance.new("Attachment")
	rootAttachment.Name = "WyvernFlightAttachmentV2"
	rootAttachment.Position = Vector3.zero
	rootAttachment.Parent = dtRoot
end

local linearVelocity = dtRoot:FindFirstChild("WyvernLinearVelocityV2")
if not linearVelocity then
	linearVelocity = Instance.new("LinearVelocity")
	linearVelocity.Name = "WyvernLinearVelocityV2"
	linearVelocity.Attachment0 = rootAttachment
	linearVelocity.RelativeTo = Enum.ActuatorRelativeTo.World
	linearVelocity.VelocityConstraintMode = Enum.VelocityConstraintMode.Vector
	linearVelocity.MaxForce = 1e6
	linearVelocity.VectorVelocity = Vector3.zero
	linearVelocity.Parent = dtRoot
end

local alignOrientation = dtRoot:FindFirstChild("WyvernAlignOrientationV2")
if not alignOrientation then
	alignOrientation = Instance.new("AlignOrientation")
	alignOrientation.Name = "WyvernAlignOrientationV2"
	alignOrientation.Attachment0 = rootAttachment
	alignOrientation.Mode = Enum.OrientationAlignmentMode.OneAttachment
	alignOrientation.MaxTorque = 1e6
	alignOrientation.Responsiveness = 12
	alignOrientation.RigidityEnabled = false
	alignOrientation.CFrame = dtRoot.CFrame
	alignOrientation.Parent = dtRoot
end

-- =============================================================================
-- Hybrid v0.3.0: GroundCollisionV022 ya no se invoca; Humanoid Config A manda en tierra.
-- =============================================================================
local GroundV01 = require(script.Parent:WaitForChild("WyvernGroundV01"))
local groundV01 = GroundV01.new(wyvern, dtRoot, rootAttachment)
local HybridGroundV030 = require(script.Parent:WaitForChild("HybridGroundV030"))
local hybrid = HybridGroundV030.new(wyvern, dtRoot, linearVelocity, alignOrientation, groundV01)
hybrid:DisableAll()

local resetting = true
local resetInProgress = false
local motionState = "GROUNDED_IDLE" -- FLIGHT | APPROACH | LANDING | GROUNDED_IDLE | GROUNDED_RUN | TAKEOFF
local groundMoveSpeed = 0
local groundLostTime = 0
local takeoffTime = 0
local recoveryTime = 0
local recoveryPlanarSpeed = 0
local obstacleDistance = math.huge

-- Calibracion Run v0.3: 30 / 39 studs/s
local GROUND_RUN_SPEED = 30
local GROUND_SPRINT_SPEED = 39
local GROUND_TURN_RATE = math.rad(60)
local TAKEOFF_VERTICAL_SPEED = 38
local TAKEOFF_TRANSITION_DURATION = 0.55
local usingGroundHorizontalDrive = false
local terrainUpFiltered = Vector3.yAxis
local MAX_GROUND_TILT_RAD = math.rad(12)
local GROUND_FORCE_PER_MASS = 450

local function setGroundHorizontalDrive(enabled)
	if usingGroundHorizontalDrive == enabled then return end
	usingGroundHorizontalDrive = enabled
	linearVelocity.ForceLimitsEnabled = true
	if enabled then
		linearVelocity.ForceLimitMode = Enum.ForceLimitMode.PerAxis
		local mass = math.max(1, dtRoot.AssemblyMass)
		local force = math.clamp(mass * GROUND_FORCE_PER_MASS, 350, 250000)
		linearVelocity.MaxAxesForce = Vector3.new(force, 0, force)
	else
		linearVelocity.ForceLimitMode = Enum.ForceLimitMode.Magnitude
		linearVelocity.MaxForce = 1e6
	end
end

-- =============================================================================
-- 2. ESTADO INTERNO DE VUELO Y ENTRADAS
-- =============================================================================
local currentSpeed = 0.0
local currentPitch = 0.0
local currentYaw = 0.0
local currentRoll = 0.0
local currentVerticalVel = 0.0

local currentTurnInput = 0.0
local currentYawRate = 0.0
local currentFlightDir = WyvernFlightConfig.SpawnHeading.Unit

local isBoosting = false
local boostTimer = 0.0
local boostElapsed = 0.0
local boostCooldownTimer = 0.0
local boostStage = "NORMAL"

local playerInputs = {
	forward = 0,
	turn = 0,
	vertical = 0,
	boost = false,
	aimTurn = 0,
	aimPitch = 0,
	aimYawError = 0,
	aimPitchError = 0,
	camAimYaw = 0,
}

local function clearPlayerInputs()
	playerInputs.forward = 0
	playerInputs.turn = 0
	playerInputs.vertical = 0
	playerInputs.boost = false
	playerInputs.aimTurn = 0
	playerInputs.aimPitch = 0
	playerInputs.aimYawError = 0
	playerInputs.aimPitchError = 0
	playerInputs.camAimYaw = 0
end

local function setAssemblyAnchored(anchored)
	for _, p in ipairs(wyvern:GetDescendants()) do
		if p:IsA("BasePart") and p.Name ~= "WyvernPhysXRunway" then
			p.Anchored = anchored
		end
	end
end

local function enforceWyvernServerOwnership()
	if not dtRoot.Parent or dtRoot.Anchored then return end
	pcall(function()
		dtRoot:SetNetworkOwner(nil)
	end)
end

-- =============================================================================
-- 2.1 GESTOR UNICO AUTORITATIVO DE MONTURA / DESMONTURA (HYBRID MOUNT V031)
-- Estados: UNMOUNTED -> MOUNTING -> MOUNTED -> DISMOUNTING -> UNMOUNTED
-- =============================================================================
local mountState = "UNMOUNTED"
local activeRider = nil
local activeRiderChar = nil
local activeRiderHum = nil
local activeRiderRoot = nil
local activeMountSessionId = 0
local mountSessionSeq = 0
local savedRiderState = nil
local sessionConnections = {}
local riderCooldowns = {}

local MOUNT_INTERACTION_MARGIN = 8.0
local REMOUNT_COOLDOWN_SECONDS = 0.25

local function publishMountAttributes()
	if not dtRoot or not dtRoot.Parent then return end
	dtRoot:SetAttribute("Wyvern_MountState", mountState)
	dtRoot:SetAttribute("Wyvern_MountSessionId", activeMountSessionId)
	dtRoot:SetAttribute("Wyvern_RiderUserId", activeRider and activeRider.UserId or 0)
	dtRoot:SetAttribute("Wyvern_RiderName", activeRider and activeRider.Name or "")
	dtRoot:SetAttribute("Wyvern_ActiveMountConnections", #sessionConnections)
end

local function disconnectSessionConnections()
	for i = #sessionConnections, 1, -1 do
		local conn = sessionConnections[i]
		sessionConnections[i] = nil
		if conn and conn.Connected then
			conn:Disconnect()
		end
	end
end

local function setPartCollisionGroup(part, groupName)
	if part and part:IsA("BasePart") then
		pcall(function()
			part.CollisionGroup = groupName
		end)
	end
end

local function isolateRiderPart(part, savedParts)
	if not part or not part:IsA("BasePart") then return end
	if savedParts and savedParts[part] == nil then
		savedParts[part] = {
			CanCollide = part.CanCollide,
			CanTouch = part.CanTouch,
			CanQuery = part.CanQuery,
			Massless = part.Massless,
			CollisionGroup = part.CollisionGroup,
		}
	end
	-- Mantiene la masa y centro de masa del ensamblaje del wyvern sin alteracion y evita choques/raycasts del jinete
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.Massless = true
	setPartCollisionGroup(part, "DragonRider")
end

local function isolateRiderForSeat(character, humanoid, riderRoot)
	local jumpEnabled = true
	pcall(function()
		jumpEnabled = humanoid:GetStateEnabled(Enum.HumanoidStateType.Jumping)
	end)

	local saved = {
		AutoRotate = humanoid.AutoRotate,
		WalkSpeed = humanoid.WalkSpeed,
		UseJumpPower = humanoid.UseJumpPower,
		JumpPower = humanoid.JumpPower,
		JumpHeight = humanoid.JumpHeight,
		PlatformStand = humanoid.PlatformStand,
		JumpStateEnabled = jumpEnabled,
		parts = {},
	}

	for _, desc in ipairs(character:GetDescendants()) do
		if desc:IsA("BasePart") then
			isolateRiderPart(desc, saved.parts)
		end
	end

	humanoid:Move(Vector3.zero, false)
	humanoid.Jump = false
	humanoid.AutoRotate = false
	humanoid.PlatformStand = false
	humanoid.WalkSpeed = 0
	humanoid.JumpPower = 0
	humanoid.JumpHeight = 0
	pcall(function()
		humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, false)
	end)

	riderRoot.AssemblyLinearVelocity = Vector3.zero
	riderRoot.AssemblyAngularVelocity = Vector3.zero

	return saved
end

local function restoreRiderFromSeat(character, humanoid, riderRoot, saved)
	if saved and saved.parts then
		for part, props in pairs(saved.parts) do
			if part and part.Parent and part:IsA("BasePart") then
				part.CanCollide = props.CanCollide
				part.CanTouch = props.CanTouch
				part.CanQuery = props.CanQuery
				part.Massless = props.Massless
				setPartCollisionGroup(part, props.CollisionGroup or "Default")
			end
		end
	elseif character and character.Parent then
		for _, desc in ipairs(character:GetDescendants()) do
			if desc:IsA("BasePart") then
				desc.Massless = false
				desc.CanTouch = true
				desc.CanQuery = true
				setPartCollisionGroup(desc, "Default")
				if desc.Name == "HumanoidRootPart" or desc.Name == "Torso" or desc.Name == "UpperTorso" or desc.Name == "LowerTorso" or desc.Name == "Head" then
					desc.CanCollide = true
				end
			end
		end
	end

	if humanoid and humanoid.Parent then
		humanoid.Jump = false
		humanoid.Sit = false
		if saved then
			humanoid.AutoRotate = saved.AutoRotate
			humanoid.PlatformStand = saved.PlatformStand
			humanoid.UseJumpPower = saved.UseJumpPower
			humanoid.JumpPower = saved.JumpPower
			humanoid.JumpHeight = saved.JumpHeight
			humanoid.WalkSpeed = saved.WalkSpeed
			pcall(function()
				humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, saved.JumpStateEnabled ~= false)
			end)
		else
			humanoid.AutoRotate = true
			humanoid.PlatformStand = false
			if humanoid.WalkSpeed <= 0 then
				humanoid.WalkSpeed = 16
			end
			if humanoid.JumpHeight <= 0 then
				humanoid.JumpHeight = 7.2
			end
			pcall(function()
				humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, true)
			end)
		end
	end

	if riderRoot and riderRoot.Parent then
		riderRoot.AssemblyLinearVelocity = Vector3.zero
		riderRoot.AssemblyAngularVelocity = Vector3.zero
	end
end

local function breakSeatWeldSafe(targetSeat)
	if not targetSeat or not targetSeat.Parent then return end
	local sw = targetSeat:FindFirstChild("SeatWeld")
	if sw and sw:IsA("Weld") then
		sw:Destroy()
	end
end

local function findSafeDismountCFrame(character)
	if not dtRoot or not dtRoot.Parent then
		return nil, "MISSING_ROOT"
	end
	local look = dtRoot.CFrame.LookVector
	local flatFwd = Vector3.new(look.X, 0, look.Z)
	if flatFwd.Magnitude < 0.01 then
		flatFwd = Vector3.new(0, 0, -1)
	else
		flatFwd = flatFwd.Unit
	end
	local baseCF = CFrame.lookAt(dtRoot.Position, dtRoot.Position + flatFwd, Vector3.yAxis)

	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	local exclude = { wyvern }
	if character and character.Parent then
		table.insert(exclude, character)
	end
	rayParams.FilterDescendantsInstances = exclude
	rayParams.RespectCanCollide = true
	rayParams.IgnoreWater = true

	local candidates = {
		Vector3.new(9.5, 4.0, 0.0),
		Vector3.new(-9.5, 4.0, 0.0),
		Vector3.new(8.5, 4.0, -5.0),
		Vector3.new(-8.5, 4.0, -5.0),
		Vector3.new(0.0, 4.0, 14.0),
		Vector3.new(0.0, 4.0, -14.0),
	}

	for _, offset in ipairs(candidates) do
		local probePos = baseCF:PointToWorldSpace(offset)
		local floorHit = Workspace:Raycast(probePos + Vector3.new(0, 8, 0), Vector3.new(0, -32, 0), rayParams)
		if floorHit and floorHit.Normal.Y >= 0.65 then
			local headroomHit = Workspace:Raycast(floorHit.Position + Vector3.new(0, 0.6, 0), Vector3.new(0, 5.5, 0), rayParams)
			if not headroomHit then
				local standPos = floorHit.Position + Vector3.new(0, 3.2, 0)
				return CFrame.lookAt(standPos, standPos + flatFwd, Vector3.yAxis), nil
			end
		end
	end

	return nil, "NO_SAFE_GROUND"
end

local function canSafelyDismountOnGround(character)
	if not hybrid.ground then
		return false, nil, "AIRBORNE"
	end
	if motionState ~= "GROUNDED_IDLE" and motionState ~= "GROUNDED_RUN" then
		return false, nil, "UNSAFE_MOTION_STATE"
	end
	if dtRoot and dtRoot.Parent and math.abs(dtRoot.AssemblyLinearVelocity.Y) > 8.0 then
		return false, nil, "VERTICAL_VELOCITY"
	end
	local safeCF, errReason = findSafeDismountCFrame(character)
	if not safeCF then
		return false, nil, errReason or "NO_SAFE_GROUND"
	end
	return true, safeCF, nil
end

local function dismountPlayer(reason, skipSafeTeleport, overrideSafeCF)
	if mountState == "UNMOUNTED" or mountState == "DISMOUNTING" then
		return false
	end

	local rider = activeRider
	local char = activeRiderChar or (rider and rider.Character)
	local hum = activeRiderHum or (char and char:FindFirstChildOfClass("Humanoid"))
	local rRoot = activeRiderRoot or (char and char:FindFirstChild("HumanoidRootPart"))
	local saved = savedRiderState

	-- Revocar inmediatamente la autorizacion e invalidar sesion antes de tocar estado fisico
	mountState = "DISMOUNTING"
	activeRider = nil
	activeRiderChar = nil
	activeRiderHum = nil
	activeRiderRoot = nil
	savedRiderState = nil
	activeMountSessionId = 0
	clearPlayerInputs()
	disconnectSessionConnections()
	publishMountAttributes()

	if hum and hum.Parent then
		hum.Jump = false
		hum.Sit = false
		if not skipSafeTeleport and hum.Health > 0 then
			local waitSteps = 0
			while waitSteps < 3 and ((seat and seat:FindFirstChild("SeatWeld") ~= nil) or hum.SeatPart ~= nil) do
				waitSteps += 1
				RunService.Heartbeat:Wait()
			end
		end
	end
	breakSeatWeldSafe(seat)
	if seat and seat.Parent then
		seat.Disabled = true
		seat.CanTouch = false
	end

	restoreRiderFromSeat(char, hum, rRoot, saved)

	if not skipSafeTeleport and char and char:IsDescendantOf(Workspace) and hum and hum.Parent and hum.Health > 0 then
		local targetCF = overrideSafeCF
		if not targetCF then
			targetCF = findSafeDismountCFrame(char)
		end
		if not targetCF and seat and seat.Parent then
			local fallbackPos = seat.Position + Vector3.new(8, 2, 0)
			targetCF = CFrame.new(fallbackPos)
		end
		if targetCF then
			char:PivotTo(targetCF)
			if rRoot and rRoot.Parent then
				rRoot.AssemblyLinearVelocity = Vector3.zero
				rRoot.AssemblyAngularVelocity = Vector3.zero
			end
		end
	end

	-- Dejar al dragon estable e independiente sin anular LinearVelocity/AlignOrientation ni soporte
	if hybrid.ground and hybrid.hum and hybrid.hum.Parent then
		hybrid.hum:Move(Vector3.zero, false)
	end
	enforceWyvernServerOwnership()

	if rider then
		riderCooldowns[rider] = os.clock() + REMOUNT_COOLDOWN_SECONDS
		if rider.Parent then
			rider:SetAttribute("WyvernMounted", false)
			rider:SetAttribute("WyvernMountSessionId", 0)
		end
	end

	mountState = "UNMOUNTED"
	publishMountAttributes()

	local wyvernValid = wyvern and wyvern.Parent == Workspace
		and dtRoot and dtRoot.Parent == wyvern
		and seat and seat.Parent == wyvern
		and hybrid.hum and hybrid.hum.Parent == wyvern and hybrid.hum.Health > 0

	mountPrompt.Enabled = (wyvernValid == true and seat.Occupant == nil)
	return true
end

local function mountPlayer(player, prevalidatedSafeCheck)
	if mountState ~= "UNMOUNTED" or activeRider ~= nil or resetting then
		return false, "BUSY"
	end
	if not wyvern or wyvern.Parent ~= Workspace or not dtRoot or dtRoot.Parent ~= wyvern then
		return false, "WYVERN_UNAVAILABLE"
	end
	if not seat or seat.Parent ~= wyvern or seat.Occupant ~= nil then
		return false, "SEAT_UNAVAILABLE"
	end
	if not hybrid.hum or hybrid.hum.Health <= 0 then
		return false, "WYVERN_DEAD"
	end
	if not player or not player:IsDescendantOf(Players) then
		return false, "INVALID_PLAYER"
	end
	if riderCooldowns[player] and os.clock() < riderCooldowns[player] then
		return false, "COOLDOWN"
	end

	local character = player.Character
	local riderHum = character and character:FindFirstChildOfClass("Humanoid")
	local riderRoot = character and character:FindFirstChild("HumanoidRootPart")
	if not character or not character:IsDescendantOf(Workspace)
		or not riderHum or riderHum.Health <= 0
		or not riderRoot or not riderRoot:IsA("BasePart") then
		return false, "CHARACTER_NOT_READY"
	end
	if riderHum:GetState() == Enum.HumanoidStateType.Dead then
		return false, "RIDER_DEAD"
	end
	if riderHum.SeatPart ~= nil then
		return false, "ALREADY_SEATED"
	end

	-- Validar distancia de interaccion autoritativa en servidor
	local maxDist = (mountPrompt.MaxActivationDistance or 14) + MOUNT_INTERACTION_MARGIN
	local distSeat = (riderRoot.Position - seat.Position).Magnitude
	local distRoot = (riderRoot.Position - dtRoot.Position).Magnitude
	if math.min(distSeat, distRoot) > maxDist then
		return false, "TOO_FAR"
	end

	-- Entrar en transicion bloqueante MOUNTING
	mountState = "MOUNTING"
	mountPrompt.Enabled = false
	mountSessionSeq += 1
	activeMountSessionId = mountSessionSeq
	activeRider = player
	activeRiderChar = character
	activeRiderHum = riderHum
	activeRiderRoot = riderRoot
	clearPlayerInputs()
	publishMountAttributes()

	savedRiderState = isolateRiderForSeat(character, riderHum, riderRoot)

	seat.Disabled = false
	seat.CanTouch = false
	seat:Sit(riderHum)

	-- Evidencia fisica de ocupacion: esperar si el SeatWeld tarda 1 step
	local tries = 0
	while seat.Occupant ~= riderHum and tries < 3 do
		if mountState ~= "MOUNTING" or not player.Parent or not character:IsDescendantOf(Workspace) or riderHum.Health <= 0 then
			break
		end
		tries += 1
		RunService.Heartbeat:Wait()
	end

	if mountState ~= "MOUNTING" or not player.Parent or not character:IsDescendantOf(Workspace) or riderHum.Health <= 0 or seat.Occupant ~= riderHum then
		dismountPlayer("mount_verify_failed", true)
		return false, "SEAT_FAILED"
	end

	-- Preservar Network Ownership en Servidor (evita flip de autoridad al sentarse)
	enforceWyvernServerOwnership()

	-- Registrar conexiones de ciclo de vida de esta sesion (desconectadas en dismountPlayer)
	table.insert(sessionConnections, riderHum.Died:Connect(function()
		if mountState == "MOUNTED" and activeRider == player then
			dismountPlayer("rider_died", true)
		end
	end))

	table.insert(sessionConnections, player.CharacterRemoving:Connect(function(removingChar)
		if mountState == "MOUNTED" and activeRider == player and (not removingChar or removingChar == character) then
			dismountPlayer("character_removing", true)
		end
	end))

	table.insert(sessionConnections, character.AncestryChanged:Connect(function()
		if mountState == "MOUNTED" and activeRider == player and not character:IsDescendantOf(Workspace) then
			dismountPlayer("character_ancestry_lost", true)
		end
	end))

	table.insert(sessionConnections, character.DescendantAdded:Connect(function(desc)
		if (mountState == "MOUNTING" or mountState == "MOUNTED") and activeRider == player and desc:IsA("BasePart") and savedRiderState then
			isolateRiderPart(desc, savedRiderState.parts)
		end
	end))

	table.insert(sessionConnections, seat:GetPropertyChangedSignal("Occupant"):Connect(function()
		if mountState == "MOUNTED" and activeRider == player and seat.Occupant ~= riderHum then
			dismountPlayer("seat_occupant_lost", false)
		end
	end))

	table.insert(sessionConnections, riderHum:GetPropertyChangedSignal("Sit"):Connect(function()
		if mountState == "MOUNTED" and activeRider == player and not riderHum.Sit then
			dismountPlayer("humanoid_unsat", false)
		end
	end))

	mountState = "MOUNTED"
	player:SetAttribute("WyvernMounted", true)
	player:SetAttribute("WyvernMountSessionId", activeMountSessionId)
	publishMountAttributes()

	return true, activeMountSessionId
end

-- =============================================================================
-- 3. RESET Y TRANSICIONES DE SUPERFICIE (V030 INTACTO)
-- =============================================================================
local function resetToAerialSpawn()
	if resetInProgress then return end
	resetInProgress = true
	resetting = true
	hybrid:DisableAll()
	motionState = "FLIGHT"
	groundMoveSpeed = 0
	groundLostTime = 0
	takeoffTime = 0
	recoveryTime = 0
	recoveryPlanarSpeed = 0
	terrainUpFiltered = Vector3.yAxis
	groundV01:DisableSupport()
	setGroundHorizontalDrive(false)
	setAssemblyAnchored(true)

	local spawnPos = WyvernFlightConfig.SpawnPosition
	currentPitch = 0.0
	currentYaw = 0.0
	currentRoll = 0.0
	currentTurnInput = 0.0
	currentYawRate = 0.0
	currentFlightDir = WyvernFlightConfig.SpawnHeading.Unit
	currentSpeed = WyvernFlightConfig.CruiseSpeed
	currentVerticalVel = 0.0
	isBoosting = false
	boostTimer = 0.0
	boostElapsed = 0.0
	boostCooldownTimer = 0.0
	boostStage = "NORMAL"

	playerInputs.aimTurn = 0.0
	playerInputs.aimPitch = 0.0
	playerInputs.aimYawError = 0.0
	playerInputs.aimPitchError = 0.0
	playerInputs.camAimYaw = 0.0

	dtRoot.CFrame = CFrame.lookAt(spawnPos, spawnPos + WyvernFlightConfig.SpawnHeading)
	dtRoot.AssemblyLinearVelocity = WyvernFlightConfig.SpawnHeading * currentSpeed
	dtRoot.AssemblyAngularVelocity = Vector3.zero

	alignOrientation.CFrame = dtRoot.CFrame
	linearVelocity.VectorVelocity = WyvernFlightConfig.SpawnHeading * currentSpeed

	task.wait(0.1)
	setAssemblyAnchored(false)
	enforceWyvernServerOwnership()
	hybrid:EnterAir(WyvernFlightConfig.SpawnHeading * currentSpeed, dtRoot.CFrame)
	dtRoot:SetAttribute("Wyvern_MotionState", motionState)
	resetting = false
	resetInProgress = false
end

local function initializeGroundedMountable()
	resetting = true
	hybrid:DisableAll()
	clearPlayerInputs()
	motionState = "GROUNDED_IDLE"
	groundMoveSpeed = 0
	groundLostTime = 0
	takeoffTime = 0
	recoveryTime = 0
	recoveryPlanarSpeed = 0
	terrainUpFiltered = Vector3.yAxis
	currentSpeed = 0
	currentPitch = 0
	currentRoll = 0
	currentVerticalVel = 0
	currentTurnInput = 0
	currentYawRate = 0
	isBoosting = false
	boostTimer = 0
	boostElapsed = 0
	boostCooldownTimer = 0
	boostStage = "NORMAL"

	setGroundHorizontalDrive(false)
	setAssemblyAnchored(false)
	enforceWyvernServerOwnership()
	hybrid:EnterGround()
	currentYaw = hybrid:GetTakeoffSeed()
	currentFlightDir = CFrame.fromEulerAnglesYXZ(0, currentYaw, 0).LookVector
	dtRoot:SetAttribute("Wyvern_MotionState", motionState)

	mountState = "UNMOUNTED"
	activeRider = nil
	activeMountSessionId = 0
	publishMountAttributes()

	seat.Disabled = true
	seat.CanTouch = false
	mountPrompt.Enabled = true
	resetting = false
end

local lastServerAimLogClock = 0.0

local function resolveSurfaceMotion(dt, sensor, defaultVelocity, defaultOrientation)
	local clearance = sensor.groundY
		and (dtRoot.Position.Y - sensor.groundY - hybrid:GetRestRootHeight())
		or math.huge

	if motionState == "FLIGHT" then
		if sensor.valid and clearance > 0.25 and clearance <= 25
			and playerInputs.vertical < -0.2 and not isBoosting then
			motionState = "APPROACH"
		else
			return defaultVelocity, defaultOrientation
		end
	end

	if motionState == "APPROACH" or motionState == "LANDING" then
		local goAround = playerInputs.vertical > 0.25 or isBoosting
		if not sensor.valid or (goAround and clearance > 2.5) then
			motionState = "FLIGHT"
			groundV01:DisableSupport()
			setGroundHorizontalDrive(false)
			return defaultVelocity, defaultOrientation
		end

		local targetSpeed
		if motionState == "APPROACH" then
			local fraction = math.clamp((clearance - 3.5) / 21.5, 0, 1)
			targetSpeed = 12 + 23 * fraction
		else
			targetSpeed = playerInputs.forward > 0.15 and 12 or 0
		end

		currentSpeed = math.max(targetSpeed, currentSpeed - 110 * dt)
		currentPitch += (0 - currentPitch) * math.clamp(5 * dt, 0, 1)
		currentRoll += (0 - currentRoll) * math.clamp(6 * dt, 0, 1)
		local orientation = CFrame.fromEulerAnglesYXZ(currentPitch, currentYaw, currentRoll)
		local dir = CFrame.fromEulerAnglesYXZ(0, currentYaw, 0).LookVector
		local descendSpeed = -math.clamp(0.5 + math.max(clearance, 0) * 0.75, 0.5, 9)
		local velocity = Vector3.new(dir.X * currentSpeed, descendSpeed, dir.Z * currentSpeed)

		if motionState == "APPROACH" and clearance <= 3.5 and currentSpeed <= 35 then
			motionState = "LANDING"
		end

		if motionState == "LANDING" and clearance <= 0.35 and currentSpeed <= 18
			and math.abs(dtRoot.AssemblyLinearVelocity.Y) <= 8 then
			motionState = "GROUNDED_IDLE"
			groundMoveSpeed = playerInputs.forward > 0.15
				and math.min(GROUND_RUN_SPEED, currentSpeed) or 0
			groundLostTime = 0
		end
		return velocity, orientation
	end

	if motionState == "TAKEOFF" then
		takeoffTime += dt
		local heading = CFrame.fromEulerAnglesYXZ(0, currentYaw, 0)
		local forward = heading.LookVector
		if takeoffTime >= TAKEOFF_TRANSITION_DURATION then
			motionState = "FLIGHT"
		end
		return Vector3.new(forward.X * currentSpeed, TAKEOFF_VERTICAL_SPEED, forward.Z * currentSpeed),
			heading
	end

	return defaultVelocity, defaultOrientation
end

-- =============================================================================
-- 4. ESCUCHA AUTORITATIVA DE REMOTES Y PROMPT
-- =============================================================================
flightInputRemote.OnServerEvent:Connect(function(player, inputPacket)
	if mountState ~= "MOUNTED" or player ~= activeRider then
		return
	end
	if type(inputPacket) ~= "table" then
		return
	end
	if tonumber(inputPacket.sessionId) ~= activeMountSessionId then
		return
	end

	playerInputs.forward = math.clamp(tonumber(inputPacket.forward) or 0, -1, 1)
	playerInputs.turn = math.clamp(tonumber(inputPacket.turn) or 0, -1, 1)
	playerInputs.vertical = math.clamp(tonumber(inputPacket.vertical) or 0, -1, 1)
	playerInputs.boost = (inputPacket.boost == true)
	playerInputs.aimTurn = math.clamp(tonumber(inputPacket.aimTurn) or 0, -1, 1)
	playerInputs.aimPitch = math.clamp(tonumber(inputPacket.aimPitch) or 0, -1, 1)
	playerInputs.aimYawError = tonumber(inputPacket.aimYawError) or 0
	playerInputs.aimPitchError = tonumber(inputPacket.aimPitchError) or 0
	playerInputs.camAimYaw = tonumber(inputPacket.camAimYaw) or 0

	local nowClock = os.clock()
	if (nowClock - lastServerAimLogClock >= 0.15) and (math.abs(playerInputs.aimTurn) > 0.01 or math.abs(playerInputs.aimPitch) > 0.01 or math.abs(playerInputs.aimYawError) > 1.0) then
		lastServerAimLogClock = nowClock
		print(string.format("[SERVER RECV AIM] player: %s | aimTurn: %+5.2f | aimPitch: %+5.2f | yawErr: %+5.1f° | pitchErr: %+5.1f° | camYaw: %+5.1f°",
			player.Name, playerInputs.aimTurn, playerInputs.aimPitch, playerInputs.aimYawError, playerInputs.aimPitchError, playerInputs.camAimYaw))
	end

	if inputPacket.boost == true and (motionState == "FLIGHT" or motionState == "APPROACH" or motionState == "LANDING") and not isBoosting and boostCooldownTimer <= 0 then
		isBoosting = true
		boostTimer = WyvernFlightConfig.BoostDuration
		boostElapsed = 0.0
		boostStage = "START"
		dtRoot:SetAttribute("Flight_BoostImpulseTick", tick())
	end
end)

resetRemote.OnServerEvent:Connect(function(player, packet)
	if mountState ~= "MOUNTED" or player ~= activeRider then
		return
	end
	if type(packet) ~= "table" or tonumber(packet.sessionId) ~= activeMountSessionId then
		return
	end
	resetToAerialSpawn()
end)

dismountRemote.OnServerEvent:Connect(function(player, packet)
	if mountState ~= "MOUNTED" or player ~= activeRider then
		return
	end
	if type(packet) ~= "table" or tonumber(packet.sessionId) ~= activeMountSessionId then
		return
	end

	local okSafe, safeCF, errReason = canSafelyDismountOnGround(activeRiderChar)
	if not okSafe then
		dismountRemote:FireClient(player, {
			accepted = false,
			reason = errReason or "AIRBORNE",
		})
		return
	end

	dismountPlayer("player_requested_x", false, safeCF)
	if player.Parent then
		dismountRemote:FireClient(player, {
			accepted = true,
			reason = "DISMOUNTED",
		})
	end
end)

mountPrompt.Triggered:Connect(function(player)
	mountPlayer(player)
end)

-- Vigilar ocupacion inesperada mientras esta UNMOUNTED (espera 1 Heartbeat para limpiar Sit y SeatPart)
seat:GetPropertyChangedSignal("Occupant"):Connect(function()
	if mountState == "UNMOUNTED" and seat.Occupant ~= nil then
		local unauthorized = seat.Occupant
		task.spawn(function()
			RunService.Heartbeat:Wait()
			if mountState == "UNMOUNTED" and unauthorized and unauthorized.Parent then
				unauthorized.Sit = false
			end
			if mountState == "UNMOUNTED" and seat.Occupant == nil then
				breakSeatWeldSafe(seat)
			end
		end)
	end
end)

Players.PlayerRemoving:Connect(function(player)
	riderCooldowns[player] = nil
	if player == activeRider and (mountState == "MOUNTING" or mountState == "MOUNTED") then
		dismountPlayer("player_removing", true)
	end
end)

wyvern.AncestryChanged:Connect(function()
	if not wyvern:IsDescendantOf(Workspace) and mountState ~= "UNMOUNTED" then
		dismountPlayer("wyvern_removed", true)
	end
end)

seat.AncestryChanged:Connect(function()
	if not seat:IsDescendantOf(wyvern) and mountState ~= "UNMOUNTED" then
		dismountPlayer("seat_removed", true)
	end
end)

-- =============================================================================
-- 5. BUCLE DE INTEGRACION FISICA (HEARTBEAT)
-- =============================================================================
local heartbeatConn = nil
heartbeatConn = RunService.Heartbeat:Connect(function(dt)
	if not wyvern:IsDescendantOf(Workspace) or not dtRoot:IsDescendantOf(wyvern) then
		if mountState ~= "UNMOUNTED" then
			dismountPlayer("dragon_missing_in_heartbeat", true)
		end
		if heartbeatConn then
			heartbeatConn:Disconnect()
			heartbeatConn = nil
		end
		return
	end

	dt = math.clamp(dt, 0.001, 0.1)
	if resetting then return end

	if hybrid.ground then
		if playerInputs.vertical > 0.5 and mountState == "MOUNTED" then
			local yaw, forward, speed = hybrid:GetTakeoffSeed()
			currentYaw = yaw
			currentFlightDir = forward
			currentSpeed = math.max(18, speed)
			currentPitch = 0
			currentRoll = 0
			currentTurnInput = 0
			currentYawRate = 0
			currentVerticalVel = TAKEOFF_VERTICAL_SPEED
			takeoffTime = 0
			groundMoveSpeed = 0
			isBoosting = false
			boostTimer = 0
			boostElapsed = 0
			boostStage = "NORMAL"
			setGroundHorizontalDrive(false)
			local orientation = CFrame.fromEulerAnglesYXZ(0, yaw, 0)
			hybrid:EnterAir(forward * currentSpeed + Vector3.new(0, TAKEOFF_VERTICAL_SPEED, 0), orientation)
			motionState = "TAKEOFF"
			dtRoot:SetAttribute("Wyvern_GroundSpeed", 0)
			dtRoot:SetAttribute("Wyvern_MotionState", motionState)
			return
		end

		motionState, groundMoveSpeed = hybrid:Step(dt, playerInputs,
			GROUND_RUN_SPEED, GROUND_SPRINT_SPEED, GROUND_TURN_RATE)
		local yaw = hybrid:GetTakeoffSeed()
		currentYaw = yaw
		dtRoot:SetAttribute("Wyvern_MotionState", motionState)
		dtRoot:SetAttribute("Wyvern_GroundSpeed", groundMoveSpeed)
		dtRoot:SetAttribute("Wyvern_CanLand", false)
		dtRoot:SetAttribute("Wyvern_ObstacleDistance", -1)
		dtRoot:SetAttribute("Wyvern_AlwaysCollidable", hybrid.hrp.CanCollide)
		dtRoot:SetAttribute("Wyvern_PhysicalSupportOnly", false)
		dtRoot:SetAttribute("Flight_Speed", groundMoveSpeed)
		dtRoot:SetAttribute("Flight_Heading", math.deg(yaw))
		dtRoot:SetAttribute("Flight_Yaw", math.deg(yaw))
		dtRoot:SetAttribute("Flight_CurrentRoll", 0)
		dtRoot:SetAttribute("Flight_IsBoosting", false)
		dtRoot:SetAttribute("Flight_BoostStage", "NORMAL")
		return
	end

	-- 1. Boost por Etapas
	if isBoosting then
		boostTimer = boostTimer - dt
		boostElapsed = boostElapsed + dt

		if boostElapsed < WyvernFlightConfig.BoostStartDuration then
			boostStage = "START"
		elseif boostElapsed < (WyvernFlightConfig.BoostStartDuration + 0.60) then
			boostStage = "ACCELERATING"
		elseif boostElapsed < (WyvernFlightConfig.BoostDuration - WyvernFlightConfig.BoostReleaseDuration) then
			boostStage = "SUSTAIN"
		else
			boostStage = "RELEASE"
		end

		if boostTimer <= 0 then
			isBoosting = false
			boostStage = "RECOVERY"
			boostCooldownTimer = WyvernFlightConfig.BoostCooldown
		end
	elseif boostCooldownTimer > 0 then
		boostCooldownTimer = math.max(0, boostCooldownTimer - dt)
		if boostCooldownTimer <= 0 then
			boostStage = "NORMAL"
		else
			boostStage = "RECOVERY"
		end
	else
		boostStage = "NORMAL"
	end

	-- 2. Dinamica de Velocidad Longitudinal
	local targetSpeed
	local currentAccel

	if isBoosting then
		targetSpeed = WyvernFlightConfig.BoostMaxSpeed
		currentAccel = WyvernFlightConfig.BoostAcceleration
	elseif playerInputs.forward > 0 then
		targetSpeed = WyvernFlightConfig.MaxSpeed
		currentAccel = WyvernFlightConfig.Acceleration
	elseif playerInputs.forward < 0 then
		targetSpeed = WyvernFlightConfig.MinSpeed
		currentAccel = WyvernFlightConfig.BrakeDeceleration
	else
		targetSpeed = WyvernFlightConfig.CruiseSpeed
		currentAccel = (currentSpeed > WyvernFlightConfig.CruiseSpeed) and WyvernFlightConfig.BoostReturnSmooth or WyvernFlightConfig.Deceleration
	end

	if currentSpeed < targetSpeed then
		currentSpeed = math.min(targetSpeed, currentSpeed + currentAccel * dt)
	elseif currentSpeed > targetSpeed then
		currentSpeed = math.max(targetSpeed, currentSpeed - currentAccel * dt)
	end

	local finalTurnIntent = math.clamp(playerInputs.turn + playerInputs.aimTurn, -1, 1)
	local finalPitchIntent = math.clamp(playerInputs.vertical + playerInputs.aimPitch, -1, 1)

	-- 3. Suavizado de Giro
	local targetTurn = finalTurnIntent
	local turnAlpha = 1.0 - math.exp(-WyvernFlightConfig.TurnResponse * dt)
	currentTurnInput = currentTurnInput + (targetTurn - currentTurnInput) * turnAlpha

	-- 4. Roll / Bank
	local maxTurnRollRad = math.rad(WyvernFlightConfig.MaxTurnRoll)
	local targetRoll = -currentTurnInput * maxTurnRollRad
	local rollRateFactor = (math.abs(targetTurn) > 0.01) and WyvernFlightConfig.RollAcceleration or WyvernFlightConfig.RollReturn
	local rollAlpha = 1.0 - math.exp(-rollRateFactor * dt)
	currentRoll = currentRoll + (targetRoll - currentRoll) * rollAlpha

	-- 5. Yaw Steering
	local bankFraction = math.clamp(math.abs(currentRoll) / maxTurnRollRad, 0, 1)
	local turnAuthority = math.pow(bankFraction, 1.25)
	local speedRatio = currentSpeed / WyvernFlightConfig.CruiseSpeed
	local speedFactor = math.clamp(speedRatio, WyvernFlightConfig.SpeedTurnMin, WyvernFlightConfig.SpeedTurnMax)
	local effectiveBaseYaw = WyvernFlightConfig.BaseYawRate * (0.30 + 0.70 * turnAuthority)
	local calculatedYawRateDeg = (effectiveBaseYaw + WyvernFlightConfig.TurnYawBonus * turnAuthority) * speedFactor
	local targetYawRate = -currentTurnInput * math.rad(calculatedYawRateDeg)
	local yawSmoothAlpha = 1.0 - math.exp(-WyvernFlightConfig.YawSmoothing * dt)
	currentYawRate = currentYawRate + (targetYawRate - currentYawRate) * yawSmoothAlpha

	if motionState == "GROUNDED_IDLE" or motionState == "GROUNDED_RUN"
		or motionState == "GROUND_RECOVERY" then
		currentYawRate = 0
		currentTurnInput = 0
	else
		currentYaw = (currentYaw + currentYawRate * dt) % (2 * math.pi)
	end

	-- 6. Pitch & Vertical
	local targetPitch
	if finalPitchIntent > 0 then
		targetPitch = math.rad(WyvernFlightConfig.MaxPitchUp) * finalPitchIntent
	elseif finalPitchIntent < 0 then
		targetPitch = math.rad(-WyvernFlightConfig.MaxPitchDown) * math.abs(finalPitchIntent)
	else
		targetPitch = 0.0
	end

	local pitchAlpha = 1.0 - math.exp(-WyvernFlightConfig.PitchSmooth * dt)
	currentPitch = currentPitch + (targetPitch - currentPitch) * pitchAlpha

	local targetVertVel = finalPitchIntent * WyvernFlightConfig.VerticalSpeed
	local vertAlpha = 1.0 - math.exp(-WyvernFlightConfig.VerticalSmooth * dt)
	currentVerticalVel = currentVerticalVel + (targetVertVel - currentVerticalVel) * vertAlpha

	-- 7. Curvatura de Trayectoria
	local dragonOrientationCF = CFrame.fromEulerAnglesYXZ(currentPitch, currentYaw, 0)
	local desiredFlightDir = dragonOrientationCF.LookVector
	local dirAlpha = 1.0 - math.exp(-WyvernFlightConfig.FlightDirectionResponse * dt)
	currentFlightDir = currentFlightDir:Lerp(desiredFlightDir, dirAlpha).Unit

	local forwardVelocity = currentFlightDir * currentSpeed
	local finalVelocity = Vector3.new(
		forwardVelocity.X,
		currentVerticalVel + (math.sin(currentPitch) * currentSpeed * 0.4),
		forwardVelocity.Z
	)

	-- Hooks de prueba v0.2.3 (solo si estan presentes)
	local testFwd = dtRoot:GetAttribute("Wyvern_TestInputForward")
	if testFwd ~= nil then playerInputs.forward = testFwd end
	local testBoost = dtRoot:GetAttribute("Wyvern_TestInputBoost")
	if testBoost ~= nil then playerInputs.boost = testBoost end
	local testVert = dtRoot:GetAttribute("Wyvern_TestInputVertical")
	if testVert ~= nil then playerInputs.vertical = testVert end
	local forcedState = dtRoot:GetAttribute("Wyvern_ForceMotionState")
	if forcedState and forcedState ~= "" then
		dtRoot:SetAttribute("Wyvern_ForceMotionState", nil)
		motionState = forcedState
		if motionState == "GROUNDED_IDLE" then
			groundMoveSpeed = 0
			currentSpeed = 0
			setGroundHorizontalDrive(true)
		elseif motionState == "FLIGHT" then
			setGroundHorizontalDrive(false)
		end
	end

	-- 8. Resolucion de superficie o actuadores de vuelo
	local sensedGround = groundV01:Sense()
	local velocityCommand, orientationCommand = resolveSurfaceMotion(
		dt, sensedGround, finalVelocity,
		CFrame.fromEulerAnglesYXZ(currentPitch, currentYaw, currentRoll)
	)
	if motionState == "GROUNDED_IDLE" then
		isBoosting = false
		boostTimer = 0
		boostElapsed = 0
		boostStage = "NORMAL"
		hybrid:EnterGround()
		motionState, groundMoveSpeed = hybrid:Step(dt, playerInputs,
			GROUND_RUN_SPEED, GROUND_SPRINT_SPEED, GROUND_TURN_RATE)
	else
		linearVelocity.VectorVelocity = velocityCommand
		alignOrientation.CFrame = orientationCommand
	end

	dtRoot:SetAttribute("Wyvern_MotionState", motionState)
	dtRoot:SetAttribute("Wyvern_GroundProbeCount", sensedGround.hitCount)
	dtRoot:SetAttribute("Wyvern_NearGround", sensedGround.nearGround == true)
	dtRoot:SetAttribute("Wyvern_NearHitCount", sensedGround.nearHitCount or 0)
	dtRoot:SetAttribute("Wyvern_NearestGroundClearance",
		sensedGround.nearestClearance ~= math.huge and sensedGround.nearestClearance or -999)
	dtRoot:SetAttribute("Wyvern_AlwaysCollidable", hybrid.hrp.CanCollide)
	dtRoot:SetAttribute("Wyvern_PhysicalSupportOnly", not hybrid.ground)
	dtRoot:SetAttribute("Wyvern_GroundRecoveryTime", recoveryTime)
	dtRoot:SetAttribute("Wyvern_GroundSpeed", groundMoveSpeed)
	dtRoot:SetAttribute("Wyvern_ObstacleDistance",
		obstacleDistance == math.huge and -1 or obstacleDistance)
	dtRoot:SetAttribute("Wyvern_RunNominalSpeed", GROUND_RUN_SPEED)
	dtRoot:SetAttribute("Wyvern_RunSprintSpeed", GROUND_SPRINT_SPEED)
	local adjustedClearance = sensedGround.groundY
		and (dtRoot.Position.Y - sensedGround.groundY - hybrid:GetRestRootHeight())
		or math.huge
	dtRoot:SetAttribute("Wyvern_GroundClearance", sensedGround.valid and adjustedClearance or -999)
	dtRoot:SetAttribute("Wyvern_CanLand", not hybrid.ground and sensedGround.valid
		and adjustedClearance > 0.25 and adjustedClearance <= 25)

	-- 9. Telemetria de vuelo
	local headingDeg = math.deg(currentYaw)
	local velHoriz = Vector3.new(currentFlightDir.X, 0, currentFlightDir.Z)
	local velHeadingDeg = (velHoriz.Magnitude > 0.001) and math.deg(math.atan2(-velHoriz.X, -velHoriz.Z)) or headingDeg
	local headingErrorDeg = ((headingDeg - velHeadingDeg + 180) % 360) - 180

	dtRoot:SetAttribute("Flight_TurnInput", math.floor(playerInputs.turn * 100) / 100)
	dtRoot:SetAttribute("Flight_CurrentRoll", math.floor(math.deg(currentRoll) * 10) / 10)
	dtRoot:SetAttribute("Flight_TargetRoll", math.floor(math.deg(targetRoll) * 10) / 10)
	dtRoot:SetAttribute("Flight_YawRate", math.floor(math.deg(currentYawRate) * 10) / 10)
	dtRoot:SetAttribute("Flight_Heading", math.floor(headingDeg * 10) / 10)
	dtRoot:SetAttribute("Flight_HeadingDeltaPerSecond", math.floor(math.deg(currentYawRate) * 10) / 10)
	dtRoot:SetAttribute("Flight_VelocityHeading", math.floor(velHeadingDeg * 10) / 10)
	dtRoot:SetAttribute("Flight_VelocityHeadingError", math.floor(headingErrorDeg * 10) / 10)
	dtRoot:SetAttribute("Flight_VelocityDirection", string.format("(%.2f, %.2f, %.2f)", currentFlightDir.X, currentFlightDir.Y, currentFlightDir.Z))
	dtRoot:SetAttribute("Flight_Speed", math.floor(currentSpeed * 10) / 10)
	dtRoot:SetAttribute("Flight_VerticalSpeed", math.floor(finalVelocity.Y * 10) / 10)
	dtRoot:SetAttribute("Flight_Pitch", math.floor(math.deg(currentPitch) * 10) / 10)
	dtRoot:SetAttribute("Flight_Roll", math.floor(math.deg(currentRoll) * 10) / 10)
	dtRoot:SetAttribute("Flight_Yaw", math.floor(headingDeg * 10) / 10)
	dtRoot:SetAttribute("Flight_IsTurning", math.abs(finalTurnIntent) > 0.05)
	dtRoot:SetAttribute("Flight_IsBoosting", isBoosting)
	dtRoot:SetAttribute("Flight_BoostStage", boostStage)
	dtRoot:SetAttribute("Flight_BoostCooldown", math.floor(boostCooldownTimer * 10) / 10)
	dtRoot:SetAttribute("Flight_State", isBoosting and "BOOST" or (finalPitchIntent > 0.2 and "CLIMB" or (finalPitchIntent < -0.2 and "DIVE" or (math.abs(finalTurnIntent) > 0.05 and "TURN" or "CRUISE"))))

	dtRoot:SetAttribute("Flight_AimYawError", math.floor(playerInputs.aimYawError * 10) / 10)
	dtRoot:SetAttribute("Flight_AimPitchError", math.floor(playerInputs.aimPitchError * 10) / 10)
	dtRoot:SetAttribute("Flight_AimTurnIntent", math.floor(playerInputs.aimTurn * 100) / 100)
	dtRoot:SetAttribute("Flight_AimPitchIntent", math.floor(playerInputs.aimPitch * 100) / 100)
	dtRoot:SetAttribute("Flight_FinalTurnIntent", math.floor(finalTurnIntent * 100) / 100)
	dtRoot:SetAttribute("Flight_FinalPitchIntent", math.floor(finalPitchIntent * 100) / 100)
	dtRoot:SetAttribute("Flight_CameraAimYaw", math.floor(playerInputs.camAimYaw * 10) / 10)
end)

-- Arranque en suelo estable e independiente esperando montura por DT_NeckMountPrompt
task.spawn(function()
	task.wait(0.25)
	initializeGroundedMountable()
	print("[FlightController V2] Hybrid Mount V031 listo en suelo (UNMOUNTED, Prompt E activo).")
end)
