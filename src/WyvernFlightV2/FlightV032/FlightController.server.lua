-- FlightController.server.lua
-- Controlador Fisico-Arcade de Vuelo, Hover, Aterrizaje Natural e Hibrido Terrestre/Montura (V032)
-- Conserva fisicas aereas R4.1/R4.2, HybridGroundV030 (Config A) y gestor autoritativo Hybrid Mount V031.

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

local hrpTouchRayParams = RaycastParams.new()
hrpTouchRayParams.FilterType = Enum.RaycastFilterType.Exclude
hrpTouchRayParams.FilterDescendantsInstances = { wyvern }
hrpTouchRayParams.RespectCanCollide = true
hrpTouchRayParams.IgnoreWater = true

local function refreshRayExclusions(riderChar)
	local excluded = { wyvern }
	if riderChar and riderChar.Parent then
		table.insert(excluded, riderChar)
	end
	groundV01.params.FilterDescendantsInstances = excluded
	hrpTouchRayParams.FilterDescendantsInstances = excluded
end

local resetting = true
local resetInProgress = false
local motionState = "GROUNDED_IDLE" -- FLIGHT | TAKEOFF | GROUNDED_IDLE | GROUNDED_RUN | GROUND_RECOVERY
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

-- V032 Hover, frenado aerodinamico independiente del FPS, aterrizaje contextual y recuperacion de impacto
local HOVER_SPEED_EPSILON = 0.25          -- studs/s: debajo se fija exactamente en 0.0 (cero deriva)
local HOVER_PASSIVE_EXP_RATE = 1.25       -- 1/s: desaceleracion progresiva al soltar W
local HOVER_PASSIVE_MAX_DECEL = 68.0      -- studs/s^2: inercia controlada a alta velocidad
local HOVER_PASSIVE_TAIL_DECEL = 22.0     -- studs/s^2: asentamiento limpio hasta 0.0
local AIRBRAKE_EXP_RATE = 2.80            -- 1/s: frenado activo con S
local AIRBRAKE_MAX_DECEL = 125.0          -- studs/s^2
local AIRBRAKE_TAIL_DECEL = 55.0          -- studs/s^2
local DIVE_ACCEL_BONUS = 28.0             -- studs/s^2 extra al picar con W
local RECOVERY_ACCEL_RATE = 45.0          -- studs/s^2 suave al retomar impulso con W desde Hover
local HOVER_DESCENT_MAX_PITCH_DEG = 14.0  -- deg: cabeceo suave cuando se desciende verticalmente con Ctrl sin W

local LANDING_AIRBORNE_GRACE = 0.35       -- s tras TAKEOFF antes de aceptar aterrizaje (histeresis)
local LANDING_CONFIRM_TIME = 0.08         -- s de confirmacion continua en banda de contacto
local LANDING_MAX_CLEARANCE = 0.90        -- studs sobre altura de reposo Config A (DT_Root a 2.67 studs)
local LANDING_MIN_CLEARANCE = -2.50       -- limite inferior antes de contacto fuerte HRP (-3.00 studs)
local LANDING_MAX_HORIZ_SPEED = 44.0      -- studs/s: compatible con GROUND_RUN/SPRINT (30..39)
local LANDING_DECEL_MAX_HORIZ_SPEED = 52.0-- studs/s: holgura adicional si esta frenando activamente
local LANDING_MIN_PITCH_DEG = -28.0
local LANDING_MAX_PITCH_DEG = 22.0
local LANDING_MAX_ROLL_DEG = 28.0
local LANDING_MAX_DESCENT_SPEED = 24.0    -- studs/s de descenso maximo para aterrizaje normal
local LANDING_MAX_ASCENT_SPEED = 3.5      -- studs/s
local LANDING_HINT_CLEARANCE = 14.0
local SKIM_CUSHION_CLEARANCE = 0.85       -- colchon para vuelo rasante a alta velocidad
local IMPACT_RECOVERY_DURATION = 0.40
local COLLISION_DEBOUNCE_WINDOW = 0.12

local airborneElapsed = 0.0
local landingConfirmTime = 0.0
local impactRecoveryTimer = 0.0
local prevAirSpeed = 0.0
local lastContactType = "NONE"
local lastTransitionReason = "init"
local lastTouchClock = -10.0
local lastTouchNormal = Vector3.yAxis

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

local function resetAirLandingTrackers()
	airborneElapsed = 0.0
	landingConfirmTime = 0.0
	impactRecoveryTimer = 0.0
	prevAirSpeed = currentSpeed
	lastContactType = "NONE"
	lastTouchClock = -10.0
	lastTouchNormal = Vector3.yAxis
end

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
	refreshRayExclusions(nil)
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
	refreshRayExclusions(character)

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
-- 3. RESET, FRENADO AEREO Y TRANSICIONES CONTEXTUALES DE SUPERFICIE (V032)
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
	resetAirLandingTrackers()
	lastTransitionReason = "reset_aerial_spawn"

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
	resetAirLandingTrackers()
	refreshRayExclusions(nil)
	lastTransitionReason = "init_grounded"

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

--- Desaceleracion independiente del framerate con asentamiento exacto a cero en Hover.
local function dampSpeedToZero(speed, expRate, maxDecel, tailDecel, dt)
	if speed <= HOVER_SPEED_EPSILON then
		return 0.0
	end
	local expDrop = speed * (1.0 - math.exp(-expRate * dt))
	local boundedDrop = math.min(expDrop, maxDecel * dt)
	local drop = math.max(boundedDrop, math.min(speed, tailDecel * dt))
	local nextSpeed = math.max(0.0, speed - drop)
	if nextSpeed <= HOVER_SPEED_EPSILON then
		return 0.0
	end
	return nextSpeed
end

--- Evalua superficie caminable bajo el wyvern (incluye terreno irregular y filtra techos sobre DT_Root).
local function evaluateLandingSurface(sensor)
	local groundY = sensor.groundY or sensor.nearestGroundY
	local normal = sensor.valid and sensor.normal or sensor.nearNormal or Vector3.yAxis
	local spread = sensor.heightSpread or 0
	local irregularWalkable = (sensor.nearHitCount or 0) >= 3 and normal.Y >= 0.78 and spread <= 5.5
	local walkable = (sensor.valid == true) or irregularWalkable

	if not hybrid.ground and (not groundY or groundY > dtRoot.Position.Y + 0.75) then
		local airFloorHit = Workspace:Raycast(
			dtRoot.Position + Vector3.new(0, 1.5, 0),
			Vector3.new(0, -100, 0),
			groundV01.params
		)
		if airFloorHit then
			groundY = airFloorHit.Position.Y
			normal = airFloorHit.Normal
			walkable = airFloorHit.Normal.Y >= 0.78
		else
			groundY = nil
			normal = Vector3.yAxis
			walkable = false
		end
	end

	if not groundY then
		return {
			groundY = nil,
			clearance = math.huge,
			normal = Vector3.yAxis,
			walkable = false,
		}
	end
	local clearance = dtRoot.Position.Y - groundY - hybrid:GetRestRootHeight()
	return {
		groundY = groundY,
		clearance = clearance,
		normal = normal,
		walkable = walkable,
	}
end

--- Resuelve colision fisica inevitable en picada/obstaculo sin atravesar superficie ni bloquear movimiento.
local function beginImpactRecovery(hitNormal, actualVel)
	if impactRecoveryTimer > 0.20 then
		return
	end
	impactRecoveryTimer = IMPACT_RECOVERY_DURATION
	landingConfirmTime = 0.0
	lastContactType = "IMPACT"
	lastTransitionReason = "impact_recovery"

	local absVy = math.abs(actualVel and actualVel.Y or currentVerticalVel)
	if currentSpeed > 15.0 then
		currentSpeed = math.clamp(currentSpeed * 0.68, 18.0, 95.0)
	end
	currentPitch = math.max(currentPitch, math.rad(6.0))
	currentRoll = currentRoll * 0.4
	currentVerticalVel = math.clamp(absVy * 0.28 + 10.0, 10.0, 22.0)

	if hitNormal and hitNormal.Y < 0.65 then
		-- Desviar rumbo suavemente respecto a pared/acantilado manteniendo autoridad del jugador
		local flatNorm = Vector3.new(hitNormal.X, 0, hitNormal.Z)
		if flatNorm.Magnitude > 0.01 then
			local nUnit = flatNorm.Unit
			local horizDir = Vector3.new(currentFlightDir.X, 0, currentFlightDir.Z)
			if horizDir.Magnitude > 0.01 then
				local refl = horizDir.Unit - 1.35 * horizDir.Unit:Dot(nUnit) * nUnit
				if refl.Magnitude > 0.05 then
					local reflUnit = refl.Unit
					currentYaw = math.atan2(-reflUnit.X, -reflUnit.Z)
					currentFlightDir = CFrame.fromEulerAnglesYXZ(currentPitch, currentYaw, 0).LookVector
				end
			end
		end
	else
		currentFlightDir = CFrame.fromEulerAnglesYXZ(currentPitch, currentYaw, 0).LookVector
	end
end

--- Transferencia atomica y de autoridad unica hacia HybridGroundV030 (Run directo si W, Idle2 si no).
local function transferToGround(dt, actualVel)
	local actualHoriz = Vector3.new(actualVel.X, 0, actualVel.Z).Magnitude
	local wantsRun = (playerInputs.forward > 0.15)
	local carryHorizSpeed = wantsRun
		and math.clamp(math.max(actualHoriz, currentSpeed * 0.9), 10.0, GROUND_SPRINT_SPEED)
		or 0.0

	groundV01:DisableSupport()
	setGroundHorizontalDrive(false)
	currentPitch = 0.0
	currentRoll = 0.0
	currentVerticalVel = 0.0
	currentTurnInput = 0.0
	currentYawRate = 0.0
	isBoosting = false
	boostTimer = 0.0
	boostElapsed = 0.0
	boostCooldownTimer = 0.0
	boostStage = "NORMAL"
	landingConfirmTime = 0.0
	impactRecoveryTimer = 0.0
	airborneElapsed = 0.0
	lastContactType = "LANDING"

	local levelDir = CFrame.fromEulerAnglesYXZ(0, currentYaw, 0).LookVector
	if wantsRun then
		dtRoot.AssemblyLinearVelocity = Vector3.new(levelDir.X * carryHorizSpeed, 0, levelDir.Z * carryHorizSpeed)
	else
		local dampHoriz = Vector3.new(actualVel.X, 0, actualVel.Z) * 0.30
		dtRoot.AssemblyLinearVelocity = Vector3.new(dampHoriz.X, 0, dampHoriz.Z)
	end
	dtRoot.AssemblyAngularVelocity = Vector3.zero

	hybrid:EnterGround()
	hybrid.yaw = currentYaw

	if wantsRun then
		hybrid.wasRunning = true
		motionState, groundMoveSpeed = hybrid:Step(dt, playerInputs,
			GROUND_RUN_SPEED, GROUND_SPRINT_SPEED, GROUND_TURN_RATE)
		if motionState ~= "GROUNDED_RUN" then
			motionState = "GROUNDED_RUN"
			groundMoveSpeed = carryHorizSpeed
		end
		currentSpeed = groundMoveSpeed
		lastTransitionReason = "grounded_run_touchdown"
	else
		hybrid.wasRunning = false
		hybrid.hum:Move(Vector3.zero, false)
		motionState = "GROUNDED_IDLE"
		groundMoveSpeed = 0
		currentSpeed = 0
		lastTransitionReason = "grounded_idle_touchdown"
	end
end

local function resolveAirSurfaceMotion(dt, sensor, defaultVelocity, defaultOrientation, actualVel, isDecelerating, hasForwardThrottle)
	local evalSurface = evaluateLandingSurface(sensor)
	local actualHoriz = Vector3.new(actualVel.X, 0, actualVel.Z).Magnitude
	local actualVy = actualVel.Y

	if motionState == "TAKEOFF" then
		takeoffTime += dt
		local heading = CFrame.fromEulerAnglesYXZ(0, currentYaw, 0)
		local forward = heading.LookVector
		if takeoffTime >= TAKEOFF_TRANSITION_DURATION then
			motionState = "FLIGHT"
			airborneElapsed = 0.0
			landingConfirmTime = 0.0
			lastTransitionReason = "flight_after_takeoff"
		end
		return Vector3.new(forward.X * currentSpeed, TAKEOFF_VERTICAL_SPEED, forward.Z * currentSpeed),
			heading, evalSurface, false
	end

	airborneElapsed += dt
	if impactRecoveryTimer > 0 then
		impactRecoveryTimer = math.max(0.0, impactRecoveryTimer - dt)
	end

	local obsProbe = groundV01:ProbeObstacle(actualHoriz)
	obstacleDistance = obsProbe.distance

	local velOut = defaultVelocity
	local oriOut = defaultOrientation
	local isClimbingIntent = (playerInputs.vertical > 0.15)
		or isBoosting
		or (hasForwardThrottle and playerInputs.aimPitch > 0.20)
	local recentPhysicalTouch = (os.clock() - lastTouchClock) <= COLLISION_DEBOUNCE_WINDOW

	-- Guardia activa durante recuperacion tras impacto para no quedar clavado contra superficie
	if impactRecoveryTimer > 0 then
		if evalSurface.groundY and evalSurface.clearance < 2.2 and velOut.Y < 6.0 then
			velOut = Vector3.new(velOut.X, math.max(velOut.Y, 10.0), velOut.Z)
		end
		return velOut, oriOut, evalSurface, false
	end

	local pitchDeg = math.deg(currentPitch)
	local rollDeg = math.deg(math.abs(currentRoll))
	local allowedSpeedCeiling = isDecelerating and LANDING_DECEL_MAX_HORIZ_SPEED or LANDING_MAX_HORIZ_SPEED
	local effectiveHorizSpeed = math.max(actualHoriz, currentSpeed)

	local speedCompatible = (actualHoriz <= allowedSpeedCeiling) and (currentSpeed <= allowedSpeedCeiling + 4.0)
	local pitchCompatible = (pitchDeg >= LANDING_MIN_PITCH_DEG) and (pitchDeg <= LANDING_MAX_PITCH_DEG)
	local rollCompatible = (rollDeg <= LANDING_MAX_ROLL_DEG)
	local vyCompatible = (actualVy <= LANDING_MAX_ASCENT_SPEED) and (actualVy >= -LANDING_MAX_DESCENT_SPEED)
	local inTouchdownBand = evalSurface.groundY ~= nil
		and evalSurface.clearance >= LANDING_MIN_CLEARANCE
		and evalSurface.clearance <= LANDING_MAX_CLEARANCE
	local settlingApproach = (actualVy <= 1.0)
		or (playerInputs.vertical < -0.10)
		or (evalSurface.clearance <= 0.35 and math.abs(actualVy) <= 3.0)
		or recentPhysicalTouch

	local canAccumulateLanding = (not isClimbingIntent)
		and (airborneElapsed >= LANDING_AIRBORNE_GRACE)
		and evalSurface.walkable
		and inTouchdownBand
		and speedCompatible
		and pitchCompatible
		and rollCompatible
		and vyCompatible
		and settlingApproach

	-- 1) Discriminar colision inevitable / impacto en picada o pared
	local wallImpact = obsProbe.blocked and obsProbe.distance <= 1.8 and effectiveHorizSpeed > 18.0
	local diveFloorImpact = evalSurface.groundY ~= nil and evalSurface.clearance <= 0.40 and (
		(actualVy < -LANDING_MAX_DESCENT_SPEED)
		or (pitchDeg < LANDING_MIN_PITCH_DEG and actualVy < -10.0)
	)
	local unexpectedPhysicalImpact = recentPhysicalTouch and not canAccumulateLanding and (
		(evalSurface.clearance <= -1.0)
		or (lastTouchNormal.Y < 0.78 and effectiveHorizSpeed > 18.0)
		or (pitchDeg < LANDING_MIN_PITCH_DEG)
		or (actualVy < -LANDING_MAX_DESCENT_SPEED)
	)

	if wallImpact or diveFloorImpact or unexpectedPhysicalImpact then
		local impactNorm = wallImpact and obsProbe.normal
			or (recentPhysicalTouch and lastTouchNormal)
			or evalSurface.normal
		beginImpactRecovery(impactNorm, actualVel)
		return Vector3.new(currentFlightDir.X * currentSpeed, currentVerticalVel, currentFlightDir.Z * currentSpeed),
			CFrame.fromEulerAnglesYXZ(currentPitch, currentYaw, currentRoll),
			evalSurface, false
	end

	-- 2) Cancelacion inmediata si hay intencion de ascenso / go-around
	if isClimbingIntent then
		landingConfirmTime = 0.0
		if lastContactType ~= "NONE" then
			lastContactType = "NONE"
		end
		if isBoosting then
			lastTransitionReason = "go_around_boost"
		elseif playerInputs.vertical > 0.15 then
			lastTransitionReason = "go_around_climb"
		end
		if evalSurface.groundY and evalSurface.clearance < -0.25 and velOut.Y < 4.0 then
			velOut = Vector3.new(velOut.X, 4.0, velOut.Z)
		end
		return velOut, oriOut, evalSurface, false
	end

	-- 3) Evaluacion conjunta de aterrizaje natural (con histeresis temporal breve)
	if canAccumulateLanding then
		local confirmRate = recentPhysicalTouch and 1.5 or 1.0
		landingConfirmTime += dt * confirmRate

		-- Amortiguacion suave en banda de posado sin forzar ni hundir garras
		local minTouchVy = (evalSurface.clearance <= 0.10)
			and -0.5
			or -math.clamp(2.5 + math.max(evalSurface.clearance, 0) * 6.0, 2.0, 10.0)
		velOut = Vector3.new(velOut.X, math.max(velOut.Y, minTouchVy), velOut.Z)
		currentPitch += (0 - currentPitch) * math.clamp(7.0 * dt, 0, 1)
		currentRoll += (0 - currentRoll) * math.clamp(8.0 * dt, 0, 1)
		oriOut = CFrame.fromEulerAnglesYXZ(currentPitch, currentYaw, currentRoll)

		if landingConfirmTime >= LANDING_CONFIRM_TIME then
			transferToGround(dt, actualVel)
			return Vector3.zero, CFrame.fromEulerAnglesYXZ(0, currentYaw, 0), evalSurface, true
		end
		lastContactType = "LANDING"
		return velOut, oriOut, evalSurface, false
	end

	landingConfirmTime = math.max(0.0, landingConfirmTime - dt * 3.0)

	-- 4) Colchon suave en vuelo rasante de alta velocidad (evita hundirse ni aterrizar por raycast)
	if evalSurface.groundY and evalSurface.clearance <= SKIM_CUSHION_CLEARANCE and evalSurface.clearance >= -3.5 and not speedCompatible then
		lastContactType = "SKIM"
		lastTransitionReason = "skim_floor_cushion"
		if evalSurface.clearance < 0.25 then
			local liftVy = math.clamp((0.35 - evalSurface.clearance) * 16.0, 1.0, 14.0)
			velOut = Vector3.new(velOut.X, math.max(velOut.Y, liftVy), velOut.Z)
			if currentPitch < math.rad(-6.0) and currentPitch >= math.rad(LANDING_MIN_PITCH_DEG) then
				currentPitch += (math.rad(-2.0) - currentPitch) * math.clamp(8.0 * dt, 0, 1)
				oriOut = CFrame.fromEulerAnglesYXZ(currentPitch, currentYaw, currentRoll)
			end
		else
			local frac = math.clamp((evalSurface.clearance - 0.25) / math.max(SKIM_CUSHION_CLEARANCE - 0.25, 0.1), 0, 1)
			local maxSink = -frac * 12.0
			velOut = Vector3.new(velOut.X, math.max(velOut.Y, maxSink), velOut.Z)
		end
		return velOut, oriOut, evalSurface, false
	end

	if lastContactType ~= "NONE" and impactRecoveryTimer <= 0 then
		lastContactType = "NONE"
	end
	return velOut, oriOut, evalSurface, false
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
-- 5. BUCLE DE INTEGRACION FISICA (HEARTBEAT) Y CONTACTO FISICO V032
-- =============================================================================
local hrpTouchedConn = nil
hrpTouchedConn = hybrid.hrp.Touched:Connect(function(otherPart)
	if hybrid.ground or resetting then return end
	if not otherPart or not otherPart.CanCollide then return end
	if wyvern:IsAncestorOf(otherPart) then return end
	if activeRiderChar and activeRiderChar:IsAncestorOf(otherPart) then return end

	lastTouchClock = os.clock()
	local probeOrigin = hybrid.hrp.Position
	local vel = dtRoot.AssemblyLinearVelocity
	local rayDir = (vel.Magnitude > 1.0) and (vel.Unit * 5.0) or Vector3.new(0, -5.0, 0)
	local hit = Workspace:Raycast(probeOrigin, rayDir, hrpTouchRayParams)
		or Workspace:Raycast(probeOrigin, Vector3.new(0, -5.0, 0), hrpTouchRayParams)
	if hit then
		lastTouchNormal = hit.Normal
	else
		lastTouchNormal = Vector3.yAxis
	end
end)

local function applyTestInputOverrides()
	local testFwd = dtRoot:GetAttribute("Wyvern_TestInputForward")
	if testFwd ~= nil then playerInputs.forward = tonumber(testFwd) or 0 end
	local testBoost = dtRoot:GetAttribute("Wyvern_TestInputBoost")
	if testBoost ~= nil then playerInputs.boost = (testBoost == true) end
	local testVert = dtRoot:GetAttribute("Wyvern_TestInputVertical")
	if testVert ~= nil then playerInputs.vertical = tonumber(testVert) or 0 end
	local testTurn = dtRoot:GetAttribute("Wyvern_TestInputTurn")
	if testTurn ~= nil then playerInputs.turn = tonumber(testTurn) or 0 end
	if playerInputs.boost and motionState == "FLIGHT" and not isBoosting and boostCooldownTimer <= 0 then
		isBoosting = true
		boostTimer = WyvernFlightConfig.BoostDuration
		boostElapsed = 0.0
		boostStage = "START"
		dtRoot:SetAttribute("Flight_BoostImpulseTick", tick())
	end
end

local heartbeatConn = nil
heartbeatConn = RunService.Heartbeat:Connect(function(dt)
	if not wyvern:IsDescendantOf(Workspace) or not dtRoot:IsDescendantOf(wyvern) then
		if mountState ~= "UNMOUNTED" then
			dismountPlayer("dragon_missing_in_heartbeat", true)
		end
		if hrpTouchedConn then
			hrpTouchedConn:Disconnect()
			hrpTouchedConn = nil
		end
		if heartbeatConn then
			heartbeatConn:Disconnect()
			heartbeatConn = nil
		end
		return
	end

	dt = math.clamp(dt, 0.001, 0.1)
	if resetting then return end

	applyTestInputOverrides()

	local forcedState = dtRoot:GetAttribute("Wyvern_ForceMotionState")
	if forcedState and forcedState ~= "" then
		dtRoot:SetAttribute("Wyvern_ForceMotionState", nil)
		motionState = forcedState
		if motionState == "GROUNDED_IDLE" then
			groundMoveSpeed = 0
			currentSpeed = 0
			setGroundHorizontalDrive(false)
			hybrid:EnterGround()
		elseif motionState == "FLIGHT" then
			setGroundHorizontalDrive(false)
			hybrid:EnterAir(currentFlightDir * currentSpeed, CFrame.fromEulerAnglesYXZ(currentPitch, currentYaw, currentRoll))
			resetAirLandingTrackers()
		end
	end

	if hybrid.ground then
		if playerInputs.vertical > 0.5 and (mountState == "MOUNTED" or dtRoot:GetAttribute("Wyvern_TestInputVertical") ~= nil) then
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
			resetAirLandingTrackers()
			lastTransitionReason = "takeoff_space"
			setGroundHorizontalDrive(false)
			local orientation = CFrame.fromEulerAnglesYXZ(0, yaw, 0)
			hybrid:EnterAir(forward * currentSpeed + Vector3.new(0, TAKEOFF_VERTICAL_SPEED, 0), orientation)
			motionState = "TAKEOFF"
			dtRoot:SetAttribute("Wyvern_GroundSpeed", 0)
			dtRoot:SetAttribute("Wyvern_MotionState", motionState)
			dtRoot:SetAttribute("Wyvern_IsHovering", false)
			dtRoot:SetAttribute("Wyvern_HoverStable", false)
			dtRoot:SetAttribute("Wyvern_ContactType", "NONE")
			dtRoot:SetAttribute("Wyvern_LastTransitionReason", lastTransitionReason)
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
		dtRoot:SetAttribute("Wyvern_IsHovering", false)
		dtRoot:SetAttribute("Wyvern_HoverStable", false)
		dtRoot:SetAttribute("Wyvern_EffectiveClearance", 0)
		dtRoot:SetAttribute("Wyvern_ContactType", lastContactType)
		dtRoot:SetAttribute("Wyvern_LandingConfirmTime", 0)
		dtRoot:SetAttribute("Wyvern_LastTransitionReason", lastTransitionReason)
		dtRoot:SetAttribute("Flight_Speed", groundMoveSpeed)
		dtRoot:SetAttribute("Flight_VerticalSpeed", 0)
		dtRoot:SetAttribute("Flight_Pitch", 0)
		dtRoot:SetAttribute("Flight_Heading", math.deg(yaw))
		dtRoot:SetAttribute("Flight_Yaw", math.deg(yaw))
		dtRoot:SetAttribute("Flight_CurrentRoll", 0)
		dtRoot:SetAttribute("Flight_IsBoosting", false)
		dtRoot:SetAttribute("Flight_BoostStage", "NORMAL")
		dtRoot:SetAttribute("Flight_State", motionState == "GROUNDED_RUN" and "RUN" or "IDLE")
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

	-- Sensor de suelo unico por paso
	local sensedGround = groundV01:Sense()
	local preEval = evaluateLandingSurface(sensedGround)

	-- 2. Dinamica de Velocidad Longitudinal (V032: Hover en 0 + frenado independiente del FPS)
	prevAirSpeed = currentSpeed
	local verticalCmd = playerInputs.vertical
	local hasForwardThrottle = (playerInputs.forward > 0.05) or isBoosting
	local activeBraking = (playerInputs.forward < -0.05) and not isBoosting
	local passiveRelease = (math.abs(playerInputs.forward) <= 0.05) and not isBoosting
	local slowLandingApproach = (verticalCmd < -0.10)
		and not isBoosting
		and (currentSpeed <= 46.0)
		and (currentPitch >= math.rad(LANDING_MIN_PITCH_DEG))
		and preEval.walkable
		and (preEval.clearance <= 38.0 and preEval.clearance > -2.5)

	if isBoosting then
		currentSpeed = math.min(WyvernFlightConfig.BoostMaxSpeed, currentSpeed + WyvernFlightConfig.BoostAcceleration * dt)
	elseif hasForwardThrottle then
		local diveFrac = (currentPitch < -math.rad(12.0))
			and math.clamp(math.sin(-currentPitch), 0, 1)
			or 0.0
		local targetMax = slowLandingApproach
			and math.clamp(math.max(currentSpeed, GROUND_RUN_SPEED), GROUND_RUN_SPEED, GROUND_SPRINT_SPEED)
			or (WyvernFlightConfig.MaxSpeed + diveFrac * 20.0)
		local effectiveAccel = (currentSpeed < 20.0)
			and RECOVERY_ACCEL_RATE
			or (WyvernFlightConfig.Acceleration + diveFrac * DIVE_ACCEL_BONUS)
		if currentSpeed < targetMax then
			currentSpeed = math.min(targetMax, currentSpeed + effectiveAccel * dt)
		elseif currentSpeed > targetMax then
			currentSpeed = math.max(targetMax, currentSpeed - 18.0 * dt)
		end
	elseif activeBraking then
		currentSpeed = dampSpeedToZero(currentSpeed, AIRBRAKE_EXP_RATE, AIRBRAKE_MAX_DECEL, AIRBRAKE_TAIL_DECEL, dt)
	else
		-- Al soltar W: reducir progresivamente hasta 0 (Hover) manteniendo inercia suave sin deriva residual
		currentSpeed = dampSpeedToZero(currentSpeed, HOVER_PASSIVE_EXP_RATE, HOVER_PASSIVE_MAX_DECEL, HOVER_PASSIVE_TAIL_DECEL, dt)
	end

	local isDecelerating = activeBraking or (passiveRelease and currentSpeed > HOVER_SPEED_EPSILON) or ((prevAirSpeed - currentSpeed) > (2.0 * dt))

	-- 3. Suavizado de Giro (Yaw libre incluso en Hover)
	local finalTurnIntent = math.clamp(playerInputs.turn + playerInputs.aimTurn, -1, 1)
	local turnAlpha = 1.0 - math.exp(-WyvernFlightConfig.TurnResponse * dt)
	currentTurnInput = currentTurnInput + (finalTurnIntent - currentTurnInput) * turnAlpha

	-- 4. Roll / Bank (suave en Hover estacionario)
	local hoverRollScale = math.clamp(currentSpeed / 30.0, 0.30, 1.0)
	local maxTurnRollRad = math.rad(WyvernFlightConfig.MaxTurnRoll)
	local targetRoll = -currentTurnInput * maxTurnRollRad * hoverRollScale
	local rollRateFactor = (math.abs(finalTurnIntent) > 0.01) and WyvernFlightConfig.RollAcceleration or WyvernFlightConfig.RollReturn
	local rollAlpha = 1.0 - math.exp(-rollRateFactor * dt)
	currentRoll = currentRoll + (targetRoll - currentRoll) * rollAlpha

	-- 5. Yaw Steering
	local bankFraction = math.clamp(math.abs(currentRoll) / math.max(0.01, maxTurnRollRad * hoverRollScale), 0, 1)
	local turnAuthority = math.pow(bankFraction, 1.25)
	local speedRatio = currentSpeed / WyvernFlightConfig.CruiseSpeed
	local speedFactor = math.clamp(speedRatio, WyvernFlightConfig.SpeedTurnMin, WyvernFlightConfig.SpeedTurnMax)
	local effectiveBaseYaw = WyvernFlightConfig.BaseYawRate * (0.30 + 0.70 * turnAuthority)
	local calculatedYawRateDeg = (effectiveBaseYaw + WyvernFlightConfig.TurnYawBonus * turnAuthority) * speedFactor
	local targetYawRate = -currentTurnInput * math.rad(calculatedYawRateDeg)
	local yawSmoothAlpha = 1.0 - math.exp(-WyvernFlightConfig.YawSmoothing * dt)
	currentYawRate = currentYawRate + (targetYawRate - currentYawRate) * yawSmoothAlpha
	currentYaw = (currentYaw + currentYawRate * dt) % (2 * math.pi)

	-- 6. Pitch & Vertical (conservar altura exacta en Hover sin entrada vertical ni avance)
	local aimPitchCmd = hasForwardThrottle and playerInputs.aimPitch or 0.0
	local finalPitchIntent = math.clamp(verticalCmd + aimPitchCmd, -1, 1)

	local targetPitch = 0.0
	if (not hasForwardThrottle and verticalCmd < -0.05 and currentSpeed <= LANDING_DECEL_MAX_HORIZ_SPEED)
		or (slowLandingApproach and aimPitchCmd >= -0.35) then
		-- Descenso controlado con Ctrl (Hover o aproximacion lenta): cabeceo moderado para posado estable
		targetPitch = math.rad(-HOVER_DESCENT_MAX_PITCH_DEG) * math.abs(verticalCmd)
	elseif finalPitchIntent > 0 then
		targetPitch = math.rad(WyvernFlightConfig.MaxPitchUp) * finalPitchIntent
	elseif finalPitchIntent < 0 then
		targetPitch = math.rad(-WyvernFlightConfig.MaxPitchDown) * math.abs(finalPitchIntent)
	end

	local pitchAlpha = 1.0 - math.exp(-WyvernFlightConfig.PitchSmooth * dt)
	currentPitch = currentPitch + (targetPitch - currentPitch) * pitchAlpha
	if math.abs(targetPitch) < 0.001 and math.abs(currentPitch) <= 0.002 then
		currentPitch = 0.0
	end

	local targetVertVel = finalPitchIntent * WyvernFlightConfig.VerticalSpeed
	local nearGroundSoftBrake = verticalCmd < -0.05
		and currentSpeed <= LANDING_DECEL_MAX_HORIZ_SPEED
		and currentPitch >= math.rad(LANDING_MIN_PITCH_DEG)
		and preEval.walkable and preEval.clearance < 12.0 and preEval.clearance > -1.0
	if nearGroundSoftBrake then
		-- Amortiguacion progresiva de Ctrl bajo 12 studs (35 -> 10 studs/s) para posado en un solo contacto
		local maxNearGroundDescent = 10.0 + math.clamp(preEval.clearance / 12.0, 0, 1) * 25.0
		targetVertVel = math.max(targetVertVel, -maxNearGroundDescent)
	end
	if impactRecoveryTimer <= 0 then
		local vertRate = WyvernFlightConfig.VerticalSmooth
		if math.abs(targetVertVel) < 0.01 and currentSpeed <= HOVER_SPEED_EPSILON then
			vertRate = WyvernFlightConfig.VerticalSmooth * 1.45
		elseif nearGroundSoftBrake and targetVertVel > currentVerticalVel then
			vertRate = WyvernFlightConfig.VerticalSmooth * 2.25
		end
		local vertAlpha = 1.0 - math.exp(-vertRate * dt)
		currentVerticalVel = currentVerticalVel + (targetVertVel - currentVerticalVel) * vertAlpha
		if math.abs(targetVertVel) < 0.01 and math.abs(currentVerticalVel) <= 0.08 then
			currentVerticalVel = 0.0
		end
	end

	-- 7. Curvatura de Trayectoria (mantener LookVector sincronizado si Hover en 0)
	local dragonOrientationCF = CFrame.fromEulerAnglesYXZ(currentPitch, currentYaw, 0)
	local desiredFlightDir = dragonOrientationCF.LookVector
	if currentSpeed <= HOVER_SPEED_EPSILON then
		currentFlightDir = desiredFlightDir
	else
		local dirAlpha = 1.0 - math.exp(-WyvernFlightConfig.FlightDirectionResponse * dt)
		currentFlightDir = currentFlightDir:Lerp(desiredFlightDir, dirAlpha).Unit
	end

	local forwardVelocity = currentFlightDir * currentSpeed
	local pitchLiftVy = (currentSpeed > HOVER_SPEED_EPSILON) and (math.sin(currentPitch) * currentSpeed * 0.4) or 0.0
	local finalVelocity = Vector3.new(
		forwardVelocity.X,
		currentVerticalVel + pitchLiftVy,
		forwardVelocity.Z
	)

	-- 8. Resolucion contextual de superficie, impacto y transferencia atomica
	local actualVel = dtRoot.AssemblyLinearVelocity
	local velocityCommand, orientationCommand, evalSurface, landed = resolveAirSurfaceMotion(
		dt, sensedGround, finalVelocity,
		CFrame.fromEulerAnglesYXZ(currentPitch, currentYaw, currentRoll),
		actualVel, isDecelerating, hasForwardThrottle
	)

	if landed then
		dtRoot:SetAttribute("Wyvern_MotionState", motionState)
		dtRoot:SetAttribute("Wyvern_GroundSpeed", groundMoveSpeed)
		dtRoot:SetAttribute("Wyvern_CanLand", false)
		dtRoot:SetAttribute("Wyvern_IsHovering", false)
		dtRoot:SetAttribute("Wyvern_HoverStable", false)
		dtRoot:SetAttribute("Wyvern_EffectiveClearance", 0)
		dtRoot:SetAttribute("Wyvern_ContactType", "LANDING")
		dtRoot:SetAttribute("Wyvern_LandingConfirmTime", 0)
		dtRoot:SetAttribute("Wyvern_LastTransitionReason", lastTransitionReason)
		dtRoot:SetAttribute("Wyvern_AlwaysCollidable", hybrid.hrp.CanCollide)
		dtRoot:SetAttribute("Wyvern_PhysicalSupportOnly", false)
		dtRoot:SetAttribute("Flight_Speed", groundMoveSpeed)
		dtRoot:SetAttribute("Flight_VerticalSpeed", 0)
		dtRoot:SetAttribute("Flight_Pitch", 0)
		dtRoot:SetAttribute("Flight_Roll", 0)
		dtRoot:SetAttribute("Flight_IsBoosting", false)
		dtRoot:SetAttribute("Flight_BoostStage", "NORMAL")
		dtRoot:SetAttribute("Flight_State", motionState == "GROUNDED_RUN" and "RUN" or "IDLE")
		return
	end

	linearVelocity.VectorVelocity = velocityCommand
	alignOrientation.CFrame = orientationCommand

	local isHovering = (motionState == "FLIGHT")
		and (currentSpeed <= HOVER_SPEED_EPSILON)
		and (math.abs(verticalCmd) <= 0.05)
		and (math.abs(velocityCommand.Y) <= 4.0)
	local hoverStable = isHovering and (math.abs(playerInputs.forward) <= 0.05) and (math.abs(verticalCmd) <= 0.05)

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
	dtRoot:SetAttribute("Wyvern_IsHovering", isHovering)
	dtRoot:SetAttribute("Wyvern_HoverStable", hoverStable)
	dtRoot:SetAttribute("Wyvern_ContactType", lastContactType)
	dtRoot:SetAttribute("Wyvern_LandingConfirmTime", math.floor(landingConfirmTime * 1000) / 1000)
	dtRoot:SetAttribute("Wyvern_LastTransitionReason", lastTransitionReason)

	local effectiveClearance = evalSurface.groundY and evalSurface.clearance or math.huge
	dtRoot:SetAttribute("Wyvern_EffectiveClearance", effectiveClearance < math.huge and math.floor(effectiveClearance * 100) / 100 or -999)
	dtRoot:SetAttribute("Wyvern_GroundClearance", sensedGround.valid and effectiveClearance or -999)
	dtRoot:SetAttribute("Wyvern_CanLand",
		not hybrid.ground
		and evalSurface.walkable
		and effectiveClearance >= -0.5
		and effectiveClearance <= LANDING_HINT_CLEARANCE
		and currentSpeed <= (LANDING_DECEL_MAX_HORIZ_SPEED + 8.0)
	)

	-- 9. Telemetria de vuelo
	local headingDeg = math.deg(currentYaw)
	local velHoriz = Vector3.new(currentFlightDir.X, 0, currentFlightDir.Z)
	local velHeadingDeg = (velHoriz.Magnitude > 0.001) and math.deg(math.atan2(-velHoriz.X, -velHoriz.Z)) or headingDeg
	local headingErrorDeg = ((headingDeg - velHeadingDeg + 180) % 360) - 180

	local flightStateLabel
	if impactRecoveryTimer > 0 then
		flightStateLabel = "RECOVERY"
	elseif isBoosting then
		flightStateLabel = "BOOST"
	elseif isHovering then
		flightStateLabel = "HOVER"
	elseif isDecelerating and currentSpeed > HOVER_SPEED_EPSILON then
		flightStateLabel = "BRAKING"
	elseif finalPitchIntent > 0.2 then
		flightStateLabel = "CLIMB"
	elseif finalPitchIntent < -0.2 then
		flightStateLabel = "DIVE"
	elseif math.abs(finalTurnIntent) > 0.05 then
		flightStateLabel = "TURN"
	else
		flightStateLabel = "CRUISE"
	end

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
	dtRoot:SetAttribute("Flight_VerticalSpeed", math.floor(velocityCommand.Y * 10) / 10)
	dtRoot:SetAttribute("Flight_Pitch", math.floor(math.deg(currentPitch) * 10) / 10)
	dtRoot:SetAttribute("Flight_Roll", math.floor(math.deg(currentRoll) * 10) / 10)
	dtRoot:SetAttribute("Flight_Yaw", math.floor(headingDeg * 10) / 10)
	dtRoot:SetAttribute("Flight_IsTurning", math.abs(finalTurnIntent) > 0.05)
	dtRoot:SetAttribute("Flight_IsBoosting", isBoosting)
	dtRoot:SetAttribute("Flight_BoostStage", boostStage)
	dtRoot:SetAttribute("Flight_BoostCooldown", math.floor(boostCooldownTimer * 10) / 10)
	dtRoot:SetAttribute("Flight_State", flightStateLabel)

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
	print("[FlightController V2] V032 listo en suelo (Hybrid Mount V031 + Hover/Frenado/Aterrizaje Natural).")
end)
