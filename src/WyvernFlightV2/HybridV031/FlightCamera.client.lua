-- FlightCamera.client.lua
-- Camara Cinematografica del Gran Wyvern (Hybrid Mount V031)
-- Activa su actualizacion de camara EXCLUSIVAMENTE cuando el jugador local esta autorizado y montado.
-- Al desmontar, morir o perder el dragon, retira el RenderStep y restaura inmediatamente la camara de Roblox.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer
local wyvernFlightV2 = ReplicatedStorage:WaitForChild("WyvernFlightV2")
local WyvernFlightConfig = require(wyvernFlightV2:WaitForChild("Config"):WaitForChild("WyvernFlightConfig"))
local FlightAimState = require(wyvernFlightV2:WaitForChild("FlightAimState"))

local CAMERA_RENDER_STEP_NAME = "WyvernFlightCameraV031"
local CAMERA_RENDER_PRIORITY = Enum.RenderPriority.Camera.Value + 1

-- Estado de camara del Wyvern (inactivo por defecto hasta montar)
local mountCameraActive = false
local customCameraEnabled = false
local renderStepBound = false
local isCameraInitialized = false
local isMouseLocked = false
local activeSessionId = 0

local currentFOV = WyvernFlightConfig.MaxFOV
local smoothBoost = 0.0
local currentCamYaw = 0.0
local currentCamPitch = 0.0
local currentCamRoll = 0.0
local currentOrbitHeight = WyvernFlightConfig.OrbitMidHeight
local currentOrbitRadius = WyvernFlightConfig.OrbitMidRadius
local smoothTargetPos = Vector3.zero
local currentLookTarget = Vector3.zero
local currentCamPos = Vector3.zero

-- Camara terrestre v0.2
local groundCameraActive = false
local groundYaw = 0.0
local groundPitch = math.rad(8)
local groundDistance = 36.0
local GROUND_SHAKE_STRENGTH = 0.85
local GROUND_ORBIT_YAW_SENSITIVITY = 0.005
local GROUND_ORBIT_PITCH_SENSITIVITY = 0.003

local lastBoostImpulseTick = 0
local impulseShakeElapsed = 999.0
local boostTimerLocal = 0.0

local mountCamConns = {}
local rootConns = {}
local charConns = {}
local observedRoot = nil

local function isDragonCandidate(inst)
	if not inst or not inst:IsA("Model") then return false end
	if inst:GetAttribute("Wyvern_IsDragon") == true then return true end
	if inst.Name == "wyvernfbx" or inst.Name == "DragonTierraRoblox" or inst.Name == "GranWyvernOscuro" then return true end
	return inst:FindFirstChild("DT_Root") ~= nil and inst:FindFirstChild("HumanoidRootPart") ~= nil
end

local function getWyvern()
	local myUserId = player.UserId
	for _, ch in ipairs(Workspace:GetChildren()) do
		if isDragonCandidate(ch) then
			local dtRoot = ch:FindFirstChild("DT_Root")
			if dtRoot and dtRoot:GetAttribute("Wyvern_MountState") == "MOUNTED" and dtRoot:GetAttribute("Wyvern_RiderUserId") == myUserId then
				return ch
			end
		end
	end
	return Workspace:FindFirstChild("wyvernfbx") or Workspace:FindFirstChild("DragonTierraRoblox") or Workspace:FindFirstChild("GranWyvernOscuro")
end

local function getDTRoot()
	local wyvern = getWyvern()
	return wyvern and wyvern:FindFirstChild("DT_Root")
end

local function isGroundedMode(root)
	if not root then return false end
	local state = root:GetAttribute("Wyvern_MotionState")
	return state == "GROUNDED_IDLE" or state == "GROUNDED_RUN" or state == "GROUND_RECOVERY"
end

local function isAuthorizedMounted()
	local root = getDTRoot()
	if not root or not root.Parent then
		return false, 0
	end
	if root:GetAttribute("Wyvern_MountState") ~= "MOUNTED" then
		return false, 0
	end
	if root:GetAttribute("Wyvern_RiderUserId") ~= player.UserId then
		return false, 0
	end
	local sid = tonumber(root:GetAttribute("Wyvern_MountSessionId")) or 0
	if sid <= 0 then
		return false, 0
	end
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not hum or hum.Health <= 0 then
		return false, 0
	end
	return true, sid
end

local function disconnectList(list)
	for i = #list, 1, -1 do
		local conn = list[i]
		list[i] = nil
		if conn and conn.Connected then
			conn:Disconnect()
		end
	end
end

local function cycleDistance(phase, contact)
	local d = math.abs(phase - contact)
	return math.min(d, 1 - d)
end

local function footfallPulse(phase)
	local a = cycleDistance(phase, 0.43) / 0.060
	local b = cycleDistance(phase, 0.83) / 0.060
	return math.clamp(math.exp(-a * a) + math.exp(-b * b), 0, 1)
end

local function setMouseLock(locked)
	if not (mountCameraActive and customCameraEnabled) then
		locked = false
	end
	isMouseLocked = locked
	FlightAimState.isMouseCaptured = locked
	UserInputService.MouseBehavior = locked and Enum.MouseBehavior.LockCenter or Enum.MouseBehavior.Default
	if not locked then
		UserInputService.MouseIconEnabled = true
	end
end

local function restoreRobloxDefaultCamera()
	local cam = Workspace.CurrentCamera
	if not cam then return end
	if cam.CameraType ~= Enum.CameraType.Custom then
		cam.CameraType = Enum.CameraType.Custom
	end
	cam.FieldOfView = 70
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum and hum.Parent then
		cam.CameraSubject = hum
	end
end

local function enforceMountedCameraProperties()
	if not (mountCameraActive and customCameraEnabled) then return end
	local cam = Workspace.CurrentCamera
	local dtRoot = getDTRoot()
	if not cam or not dtRoot then return end
	if cam.CameraType ~= Enum.CameraType.Scriptable then
		cam.CameraType = Enum.CameraType.Scriptable
	end
	if cam.CameraSubject ~= dtRoot then
		cam.CameraSubject = dtRoot
	end
end

local exitMountedCamera

local function stepFlightCamera(dt)
	local ok, err = pcall(function()
		local authorized, _sid = isAuthorizedMounted()
		if not authorized or not mountCameraActive or not customCameraEnabled then
			if not authorized and mountCameraActive then
				exitMountedCamera("auth_lost_in_step")
			end
			return
		end

		local dtRoot = getDTRoot()
		local camera = Workspace.CurrentCamera
		if not dtRoot or not camera then return end

		if camera.CameraType ~= Enum.CameraType.Scriptable then
			camera.CameraType = Enum.CameraType.Scriptable
		end

		dt = math.clamp(dt, 0.001, 0.1)

		local rootCF = dtRoot.CFrame
		local velocity = dtRoot.AssemblyLinearVelocity
		local speed = velocity.Magnitude
		local isBoosting = dtRoot:GetAttribute("Flight_IsBoosting") or false
		local boostImpulseTick = dtRoot:GetAttribute("Flight_BoostImpulseTick") or 0

		-- Modo terrestre: camara orbital libre del Wyvern
		if isGroundedMode(dtRoot) then
			if not groundCameraActive then
				groundCameraActive = true
				local forward = rootCF.LookVector
				groundYaw = math.atan2(-forward.X, -forward.Z)
				groundPitch = math.rad(8)
				groundDistance = math.clamp(groundDistance, 23, 65)
				if not isCameraInitialized then
					local forwardHoriz = Vector3.new(forward.X, 0, forward.Z)
					local target0 = rootCF.Position + Vector3.new(0, 5.2, 0) + (forwardHoriz.Magnitude > 0.001 and forwardHoriz.Unit or Vector3.new(0, 0, -1)) * 2.5
					local camBehind0 = CFrame.Angles(0, groundYaw, 0) * Vector3.new(0, 0, 1)
					currentLookTarget = target0
					currentCamPos = target0 + camBehind0 * (groundDistance * math.cos(groundPitch)) + Vector3.new(0, 6.0 + math.sin(groundPitch) * groundDistance, 0)
					smoothTargetPos = target0
					currentFOV = 73
					isCameraInitialized = true
				end
			end

			local groundShakeSetting = math.clamp(
				tonumber(player:GetAttribute("WyvernGroundShakeStrength")) or GROUND_SHAKE_STRENGTH,
				0, 1.5
			)

			local horizontalSpeed = Vector3.new(velocity.X, 0, velocity.Z).Magnitude
			local nominalRunSpeed = dtRoot:GetAttribute("Wyvern_RunNominalSpeed") or 30
			local running = dtRoot:GetAttribute("Wyvern_MotionState") == "GROUNDED_RUN"
			local runWeight = running and math.clamp(horizontalSpeed / nominalRunSpeed, 0, 1.2) or 0

			local phase = dtRoot:GetAttribute("Wyvern_RunPhaseLocal")
			local stamp = dtRoot:GetAttribute("Wyvern_RunPhaseStamp")
			local base = dtRoot:GetAttribute("Wyvern_RunPhaseBase")
			local rate = dtRoot:GetAttribute("Wyvern_RunPhaseRate")
			if type(stamp) == "number" and type(base) == "number"
				and type(rate) == "number" and base >= 0 then
				phase = (base + math.clamp(Workspace:GetServerTimeNow() - stamp, 0, 0.4) * rate) % 1
			end
			local pulse = 0.0
			local bob = 0.0
			if running and type(phase) == "number" and phase >= 0 then
				pulse = footfallPulse(phase)
				bob = math.sin(phase * math.pi * 4)
			end

			local forwardHorizontal = Vector3.new(rootCF.LookVector.X, 0, rootCF.LookVector.Z)
			if forwardHorizontal.Magnitude < 0.001 then forwardHorizontal = Vector3.new(0, 0, -1) end
			local followTarget = rootCF.Position + Vector3.new(0, 5.2, 0) + forwardHorizontal.Unit * 2.5
			local camBehind = (CFrame.Angles(0, groundYaw, 0) * Vector3.new(0, 0, 1))
			local height = 6.0 + math.sin(groundPitch) * groundDistance
			local offset = camBehind * (groundDistance * math.cos(groundPitch))
			local desiredCam = followTarget + offset + Vector3.new(0, height, 0)

			local rayParams = RaycastParams.new()
			rayParams.FilterType = Enum.RaycastFilterType.Exclude
			local excluded = { getWyvern() }
			if player.Character then table.insert(excluded, player.Character) end
			rayParams.FilterDescendantsInstances = excluded
			rayParams.RespectCanCollide = true
			local rayVec = desiredCam - followTarget
			if rayVec.Magnitude > 0.01 then
				local hit = Workspace:Raycast(followTarget, rayVec, rayParams)
				if hit then desiredCam = hit.Position - rayVec.Unit * 1.0 end
			end

			local camAlpha = 1.0 - math.exp(-7 * dt)
			local lookAlpha = 1.0 - math.exp(-11 * dt)
			currentCamPos = currentCamPos:Lerp(desiredCam, camAlpha)
			currentLookTarget = currentLookTarget:Lerp(followTarget, lookAlpha)

			local impact = pulse * runWeight * groundShakeSetting
			local bodyBob = bob * 0.055 * runWeight * groundShakeSetting
			local cameraBase = CFrame.lookAt(currentCamPos, currentLookTarget)
			local subtleShake = CFrame.new(0, bodyBob - impact * 0.20, 0)
				* CFrame.Angles(impact * math.rad(0.50), 0,
					math.sin((phase or 0) * math.pi * 2) * math.rad(0.22) * runWeight * groundShakeSetting)
			camera.CFrame = cameraBase * subtleShake

			local targetGroundFOV = 73 + 5 * math.clamp(horizontalSpeed / nominalRunSpeed, 0, 1.2)
			currentFOV += (targetGroundFOV - currentFOV) * (1.0 - math.exp(-5 * dt))
			camera.FieldOfView = math.clamp(currentFOV, 60, 85)
			return
		elseif groundCameraActive then
			groundCameraActive = false
			local fwd = rootCF.LookVector
			local heading = math.atan2(-fwd.X, -fwd.Z)
			local p = math.asin(math.clamp(fwd.Y, -0.99, 0.99))
			FlightAimState:ResetAim(heading, p)
			currentCamYaw = groundYaw
			currentCamPitch = groundPitch
		end

		if boostImpulseTick ~= lastBoostImpulseTick and boostImpulseTick > 0 then
			lastBoostImpulseTick = boostImpulseTick
			impulseShakeElapsed = 0.0
			boostTimerLocal = 0.0
		end

		if isBoosting then
			boostTimerLocal = boostTimerLocal + dt
		else
			boostTimerLocal = 0.0
		end
		impulseShakeElapsed = impulseShakeElapsed + dt

		local boostTarget = isBoosting and 1.0 or 0.0
		local boostStep = dt / WyvernFlightConfig.BoostTransitionSpeed
		if smoothBoost < boostTarget then
			smoothBoost = math.min(boostTarget, smoothBoost + boostStep)
		elseif smoothBoost > boostTarget then
			smoothBoost = math.max(boostTarget, smoothBoost - boostStep)
		end

		local dragonVisualCenter = rootCF:PointToWorldSpace(WyvernFlightConfig.VisualCenterOffset)
		if not isCameraInitialized or (smoothTargetPos - dragonVisualCenter).Magnitude > 60.0 then
			smoothTargetPos = dragonVisualCenter
			local forwardHoriz = Vector3.new(rootCF.LookVector.X, 0, rootCF.LookVector.Z)
			local initYaw = (forwardHoriz.Magnitude > 0.001) and math.atan2(-forwardHoriz.X, -forwardHoriz.Z) or 0.0
			local initPitch = math.asin(math.clamp(rootCF.LookVector.Y, -0.99, 0.99))
			FlightAimState:ResetAim(initYaw, initPitch)
			currentCamYaw = initYaw
			currentCamPitch = initPitch
			currentOrbitHeight = WyvernFlightConfig.OrbitMidHeight
			currentOrbitRadius = WyvernFlightConfig.OrbitMidRadius
			local camHorizDir = (CFrame.Angles(0, currentCamYaw, 0) * Vector3.new(0, 0, 1))
			currentCamPos = smoothTargetPos + (camHorizDir * currentOrbitRadius) + Vector3.new(0, currentOrbitHeight, 0)
			currentLookTarget = smoothTargetPos + (rootCF.LookVector * 10.0)
			currentFOV = WyvernFlightConfig.MaxFOV
			isCameraInitialized = true
		else
			local alphaTarget = 1.0 - math.exp(-WyvernFlightConfig.TargetSmooth * dt)
			smoothTargetPos = smoothTargetPos:Lerp(dragonVisualCenter, alphaTarget)
		end

		local pitchAngle = math.asin(math.clamp(rootCF.LookVector.Y, -0.99, 0.99))
		local targetHeight, targetRadius

		if pitchAngle >= 0 then
			local t = math.clamp(pitchAngle / math.rad(WyvernFlightConfig.MaxPitchUp), 0, 1)
			targetHeight = WyvernFlightConfig.OrbitMidHeight + (WyvernFlightConfig.OrbitTopHeight - WyvernFlightConfig.OrbitMidHeight) * t
			targetRadius = WyvernFlightConfig.OrbitMidRadius + (WyvernFlightConfig.OrbitTopRadius - WyvernFlightConfig.OrbitMidRadius) * t
		else
			local t = math.clamp(-pitchAngle / math.rad(WyvernFlightConfig.MaxPitchDown), 0, 1)
			targetHeight = WyvernFlightConfig.OrbitMidHeight + (WyvernFlightConfig.OrbitBotHeight - WyvernFlightConfig.OrbitMidHeight) * t
			targetRadius = WyvernFlightConfig.OrbitMidRadius + (WyvernFlightConfig.OrbitBotRadius - WyvernFlightConfig.OrbitMidRadius) * t
		end

		local alphaOrbit = 1.0 - math.exp(-WyvernFlightConfig.PositionSmooth * dt)
		currentOrbitHeight = currentOrbitHeight + (targetHeight - currentOrbitHeight) * alphaOrbit
		currentOrbitRadius = currentOrbitRadius + (targetRadius - currentOrbitRadius) * alphaOrbit

		local zoomFactor = math.pow(math.clamp(WyvernFlightConfig.DefaultZAxis, 0, 1), WyvernFlightConfig.ZoomCurvePower)
		local currentZoom = WyvernFlightConfig.MaxZoom + (WyvernFlightConfig.MinZoom - WyvernFlightConfig.MaxZoom) * zoomFactor
		local boostPullback = smoothBoost * WyvernFlightConfig.BoostCameraPullback
		local totalOrbitDistance = (currentOrbitRadius * currentZoom) + boostPullback

		local diffAimYaw = (FlightAimState.playerAimYaw - currentCamYaw)
		diffAimYaw = (diffAimYaw + math.pi) % (2 * math.pi) - math.pi
		local alphaCamRot = 1.0 - math.exp(-WyvernFlightConfig.RotationSmooth * dt)
		currentCamYaw = currentCamYaw + diffAimYaw * alphaCamRot

		local diffAimPitch = (FlightAimState.playerAimPitch - currentCamPitch)
		local alphaCamPitch = 1.0 - math.exp(-WyvernFlightConfig.PitchSmooth * dt)
		currentCamPitch = currentCamPitch + diffAimPitch * alphaCamPitch

		local camHorizDir = (CFrame.Angles(0, currentCamYaw, 0) * Vector3.new(0, 0, 1))
		local desiredCamPos = smoothTargetPos + (camHorizDir * totalOrbitDistance) + Vector3.new(0, currentOrbitHeight - math.sin(currentCamPitch) * 6.0, 0)
		local alphaPos = 1.0 - math.exp(-WyvernFlightConfig.PositionSmooth * dt)
		currentCamPos = currentCamPos:Lerp(desiredCamPos, alphaPos)

		local camAimDir = FlightAimState:GetAimDirection()
		local lookAheadDistance = math.clamp(speed * WyvernFlightConfig.LookAheadFactor, 4.0, 24.0)
		local desiredLookTarget = smoothTargetPos + (camAimDir * lookAheadDistance)
		local alphaTargetLook = 1.0 - math.exp(-WyvernFlightConfig.TargetSmooth * dt)
		currentLookTarget = currentLookTarget:Lerp(desiredLookTarget, alphaTargetLook)

		local dragonRollRad = math.rad(dtRoot:GetAttribute("Flight_Roll") or 0.0)
		local targetCamRoll = dragonRollRad * WyvernFlightConfig.CameraBankFactor
		currentCamRoll = currentCamRoll + (targetCamRoll - currentCamRoll) * (1.0 - math.exp(-8.0 * dt))

		local baseLookAtCF = CFrame.lookAt(currentCamPos, currentLookTarget)
		local bankedCF = baseLookAtCF * CFrame.Angles(0, 0, currentCamRoll)

		local flapWave = isBoosting and math.max(0, math.sin(boostTimerLocal * math.pi * 2 * 1.6)) or 0.0
		local targetFOV = WyvernFlightConfig.MaxFOV + (smoothBoost * WyvernFlightConfig.BoostSustainedFOV) + (smoothBoost * flapWave * WyvernFlightConfig.BoostImpulseFOV)
		local alphaFOV = 1.0 - math.exp(-WyvernFlightConfig.FOVSmooth * dt)
		currentFOV = currentFOV + (targetFOV - currentFOV) * alphaFOV
		camera.FieldOfView = math.clamp(currentFOV, 35.0, 100.0)

		local extraImpulseAmp = 0.0
		if impulseShakeElapsed < WyvernFlightConfig.ImpulseShakeDuration then
			local tImpulse = impulseShakeElapsed / WyvernFlightConfig.ImpulseShakeDuration
			extraImpulseAmp = WyvernFlightConfig.ImpulseShakeAmp * math.pow(1.0 - tImpulse, 2.0)
		end

		local baseShakeAmp = (isBoosting and WyvernFlightConfig.BoostShakeAmpMult or WyvernFlightConfig.BaseShakeAmpMult)
		local totalShakeAmp = baseShakeAmp + extraImpulseAmp
		local shakeFreq = (isBoosting and WyvernFlightConfig.BoostShakeFreqMult or WyvernFlightConfig.BaseShakeFreqMult)

		local tNow = tick()
		local noisePitch = math.noise(tNow * shakeFreq * 5.2, 11.2, 0) * (0.007 * totalShakeAmp)
		local noiseYaw = math.noise(tNow * shakeFreq * 4.7, 23.4, 0) * (0.007 * totalShakeAmp)
		local noiseRoll = math.noise(tNow * shakeFreq * 6.1, 37.8, 0) * (0.010 * totalShakeAmp)
		local noiseX = math.noise(tNow * shakeFreq * 7.0, 49.1, 0) * (0.10 * totalShakeAmp)
		local noiseY = math.noise(tNow * shakeFreq * 6.5, 62.3, 0) * (0.10 * totalShakeAmp)

		camera.CFrame = bankedCF * CFrame.new(noiseX, noiseY, 0) * CFrame.Angles(noisePitch, noiseYaw, noiseRoll)
	end)
	if not ok then
		warn("[FlightCamera V2] Recuperacion segura activada por error:", err)
		exitMountedCamera("render_error")
	end
end

local function unbindCameraStep()
	if renderStepBound then
		renderStepBound = false
		pcall(function()
			RunService:UnbindFromRenderStep(CAMERA_RENDER_STEP_NAME)
		end)
	end
end

local function bindCameraStep()
	if not renderStepBound then
		renderStepBound = true
		RunService:BindToRenderStep(CAMERA_RENDER_STEP_NAME, CAMERA_RENDER_PRIORITY, stepFlightCamera)
	end
end

local function attachCurrentCameraWatchers()
	local cam = Workspace.CurrentCamera
	if not cam then return end
	table.insert(mountCamConns, cam:GetPropertyChangedSignal("CameraSubject"):Connect(function()
		if mountCameraActive and customCameraEnabled then
			local dtRoot = getDTRoot()
			if dtRoot and cam.CameraSubject ~= dtRoot then
				cam.CameraSubject = dtRoot
				cam.CameraType = Enum.CameraType.Scriptable
			end
		end
	end))
	table.insert(mountCamConns, cam:GetPropertyChangedSignal("CameraType"):Connect(function()
		if mountCameraActive and customCameraEnabled and cam.CameraType ~= Enum.CameraType.Scriptable then
			cam.CameraType = Enum.CameraType.Scriptable
		end
	end))
end

local function enterMountedCamera(sessionId)
	if mountCameraActive and activeSessionId == sessionId then
		return
	end
	disconnectList(mountCamConns)
	unbindCameraStep()

	mountCameraActive = true
	customCameraEnabled = true
	activeSessionId = sessionId
	isCameraInitialized = false
	groundCameraActive = false
	smoothBoost = 0.0
	lastBoostImpulseTick = 0
	impulseShakeElapsed = 999.0
	boostTimerLocal = 0.0
	currentFOV = WyvernFlightConfig.MaxFOV

	local dtRoot = getDTRoot()
	if dtRoot then
		local f = dtRoot.CFrame.LookVector
		local horiz = Vector3.new(f.X, 0, f.Z)
		local yaw0 = horiz.Magnitude > 0.001 and math.atan2(-horiz.X, -horiz.Z) or 0.0
		local pitch0 = math.asin(math.clamp(f.Y, -0.99, 0.99))
		FlightAimState:ResetAim(yaw0, pitch0)
		setMouseLock(not isGroundedMode(dtRoot))
	else
		setMouseLock(false)
	end

	table.insert(mountCamConns, UserInputService.InputBegan:Connect(function(input, gameProcessed)
		if gameProcessed or not mountCameraActive then return end
		if input.UserInputType == Enum.UserInputType.MouseButton1 and customCameraEnabled then
			if not isMouseLocked then
				setMouseLock(true)
			end
		elseif input.KeyCode == Enum.KeyCode.M and customCameraEnabled then
			setMouseLock(not isMouseLocked)
		elseif input.KeyCode == Enum.KeyCode.C then
			customCameraEnabled = not customCameraEnabled
			if customCameraEnabled then
				bindCameraStep()
				enforceMountedCameraProperties()
			else
				unbindCameraStep()
				setMouseLock(false)
				restoreRobloxDefaultCamera()
			end
		end
	end))

	table.insert(mountCamConns, UserInputService.InputChanged:Connect(function(input, _gameProcessed)
		if not (mountCameraActive and customCameraEnabled) then return end
		if input.UserInputType == Enum.UserInputType.MouseMovement then
			local rmbHeld = UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton2)
			if isMouseLocked or rmbHeld then
				if groundCameraActive then
					groundYaw = groundYaw - input.Delta.X * GROUND_ORBIT_YAW_SENSITIVITY
					groundPitch = math.clamp(
						groundPitch - input.Delta.Y * GROUND_ORBIT_PITCH_SENSITIVITY,
						math.rad(-25), math.rad(55)
					)
				else
					FlightAimState:ApplyMouseDelta(
						input.Delta.X,
						input.Delta.Y,
						WyvernFlightConfig.MouseSensitivity,
						WyvernFlightConfig.MaxPitchUp,
						WyvernFlightConfig.MaxPitchDown
					)
				end
			else
				FlightAimState.lastMouseDeltaX = input.Delta.X
				FlightAimState.lastMouseDeltaY = input.Delta.Y
			end
		elseif input.UserInputType == Enum.UserInputType.MouseWheel and groundCameraActive then
			groundDistance = math.clamp(groundDistance - input.Position.Z * 3, 23, 65)
		end
	end))

	table.insert(mountCamConns, Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
		if mountCameraActive and customCameraEnabled then
			enforceMountedCameraProperties()
		end
	end))

	attachCurrentCameraWatchers()
	enforceMountedCameraProperties()
	bindCameraStep()
end

exitMountedCamera = function(_reason)
	local wasActive = mountCameraActive or customCameraEnabled or renderStepBound or isMouseLocked
	mountCameraActive = false
	customCameraEnabled = false
	activeSessionId = 0
	isCameraInitialized = false
	groundCameraActive = false
	isMouseLocked = false

	unbindCameraStep()
	disconnectList(mountCamConns)

	FlightAimState.isMouseCaptured = false
	FlightAimState:ResetAim(0, 0)
	UserInputService.MouseBehavior = Enum.MouseBehavior.Default
	UserInputService.MouseIconEnabled = true

	if wasActive then
		restoreRobloxDefaultCamera()
		-- Refresco al siguiente frame por si Seat/PlayerModule reasigno CameraSubject durante el desmontaje
		task.defer(function()
			if not mountCameraActive then
				restoreRobloxDefaultCamera()
			end
		end)
	end
end

local function reconcileMountCamera()
	local authorized, sid = isAuthorizedMounted()
	if authorized then
		enterMountedCamera(sid)
	else
		exitMountedCamera("reconcile_unmounted")
	end
end

-- Diagnostico de delta mouse solo cuando montado
local debugMouseDelta = wyvernFlightV2:FindFirstChild("DebugMouseDelta")
if not debugMouseDelta then
	debugMouseDelta = Instance.new("BindableEvent")
	debugMouseDelta.Name = "DebugMouseDelta"
	debugMouseDelta.Parent = wyvernFlightV2
end
debugMouseDelta.Event:Connect(function(dx, dy)
	if mountCameraActive and customCameraEnabled then
		FlightAimState:ApplyMouseDelta(
			dx, dy,
			WyvernFlightConfig.MouseSensitivity,
			WyvernFlightConfig.MaxPitchUp,
			WyvernFlightConfig.MaxPitchDown
		)
	end
end)

local observedWyvern = nil
local wyvernConns = {}

local function bindRootWatchers()
	local root = getDTRoot()
	if not root then
		observedRoot = nil
		disconnectList(rootConns)
		exitMountedCamera("root_missing")
		return
	end
	if root ~= observedRoot then
		disconnectList(rootConns)
		observedRoot = root
		table.insert(rootConns, root:GetAttributeChangedSignal("Wyvern_MountState"):Connect(reconcileMountCamera))
		table.insert(rootConns, root:GetAttributeChangedSignal("Wyvern_RiderUserId"):Connect(reconcileMountCamera))
		table.insert(rootConns, root:GetAttributeChangedSignal("Wyvern_MountSessionId"):Connect(reconcileMountCamera))
		table.insert(rootConns, root.AncestryChanged:Connect(function()
			if not root:IsDescendantOf(Workspace) then
				observedRoot = nil
				disconnectList(rootConns)
				exitMountedCamera("root_removed")
			end
		end))
	end
	reconcileMountCamera()
end

local function observeWyvern()
	local wyv = getWyvern()
	if wyv ~= observedWyvern then
		disconnectList(wyvernConns)
		observedWyvern = wyv
		if wyv and wyv.Parent then
			table.insert(wyvernConns, wyv.ChildAdded:Connect(function(child)
				if child.Name == "DT_Root" then
					bindRootWatchers()
				end
			end))
			table.insert(wyvernConns, wyv.AncestryChanged:Connect(function()
				if not wyv:IsDescendantOf(Workspace) then
					observedWyvern = nil
					disconnectList(wyvernConns)
					bindRootWatchers()
				end
			end))
		end
	end
	bindRootWatchers()
end

local function bindCharacterWatchers(char)
	disconnectList(charConns)
	if not char then return end
	local hum = char:FindFirstChildOfClass("Humanoid") or char:WaitForChild("Humanoid", 5)
	if hum and hum.Parent then
		table.insert(charConns, hum.Died:Connect(function()
			exitMountedCamera("local_humanoid_died")
		end))
		table.insert(charConns, hum:GetPropertyChangedSignal("SeatPart"):Connect(function()
			observeWyvern()
		end))
	end
	table.insert(charConns, char.AncestryChanged:Connect(function()
		if not char:IsDescendantOf(Workspace) then
			exitMountedCamera("local_char_removed")
		end
	end))
end

player.CharacterAdded:Connect(function(char)
	exitMountedCamera("character_added")
	bindCharacterWatchers(char)
	task.defer(observeWyvern)
end)

player.CharacterRemoving:Connect(function()
	disconnectList(charConns)
	exitMountedCamera("character_removing")
end)

player:GetAttributeChangedSignal("WyvernMounted"):Connect(observeWyvern)
player:GetAttributeChangedSignal("WyvernMountSessionId"):Connect(observeWyvern)

Workspace.ChildAdded:Connect(function(child)
	if isDragonCandidate(child) then
		task.defer(observeWyvern)
	end
end)

if player.Character then
	bindCharacterWatchers(player.Character)
end
observeWyvern()
task.spawn(function()
	local w = getWyvern() or Workspace:WaitForChild("wyvernfbx", 10)
	if w then
		w:WaitForChild("DT_Root", 10)
		observeWyvern()
	end
end)

print("[FlightCamera V2] Hybrid Mount V031 listo (inactivo hasta montar).")
