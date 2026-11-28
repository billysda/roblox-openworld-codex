-- Input.client.lua
-- Captura de Controles de Vuelo/Tierra del Gran Wyvern (Hybrid Mount V031)
-- Cuando DESMONTADO: cero bindings activos, cero envio a servidor, HUD oculto, WASD y Space 100% del jugador.
-- Cuando MONTADO: captura exclusiva con ContextActionService (priority Default+50, Sink), X solicita desmontar en tierra.

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local player = Players.LocalPlayer
local wyvernFlightV2 = ReplicatedStorage:WaitForChild("WyvernFlightV2")
local WyvernFlightConfig = require(wyvernFlightV2:WaitForChild("Config"):WaitForChild("WyvernFlightConfig"))
local FlightAimState = require(wyvernFlightV2:WaitForChild("FlightAimState"))

local remotesFolder = wyvernFlightV2:WaitForChild("Remotes")
local flightInputRemote = remotesFolder:WaitForChild("FlightInput")
local resetRemote = remotesFolder:WaitForChild("ResetCommand")
local dismountRemote = remotesFolder:WaitForChild("DismountRequest")

local INPUT_RENDER_STEP_NAME = "WyvernInputSyncV031"
local MOUNTED_ACTION_PRIORITY = Enum.ContextActionPriority.Default.Value + 50
local ACTION_NAMES = {
	Forward = "WyvernV031_Forward",
	Turn = "WyvernV031_Turn",
	Vertical = "WyvernV031_Vertical",
	Boost = "WyvernV031_Boost",
	Dismount = "WyvernV031_Dismount",
	Reset = "WyvernV031_Reset",
}

local wyvernRef = nil
local dtRootRef = nil
local inputSessionActive = false
local activeSessionId = 0
local renderStepBound = false
local lastSync = 0
local syncInterval = 1 / 30
local lastDismountReqClock = 0
local lastAimLogClock = 0
local currentAimTurnIntent = 0.0
local currentAimPitchIntent = 0.0
local feedbackText = ""
local feedbackExpireClock = 0

local sessionConns = {}
local rootConns = {}
local charConns = {}
local observedRoot = nil

local activeInputs = {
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

local function getDTRoot()
	if dtRootRef and dtRootRef.Parent then
		return dtRootRef
	end
	local wyv = Workspace:FindFirstChild("wyvernfbx") or Workspace:FindFirstChild("DragonTierraRoblox")
	if wyv then
		wyvernRef = wyv
		dtRootRef = wyv:FindFirstChild("DT_Root")
		return dtRootRef
	end
	dtRootRef = nil
	wyvernRef = nil
	return nil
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

local function clearActiveInputs()
	activeInputs.forward = 0
	activeInputs.turn = 0
	activeInputs.vertical = 0
	activeInputs.boost = false
	activeInputs.aimTurn = 0
	activeInputs.aimPitch = 0
	activeInputs.aimYawError = 0
	activeInputs.aimPitchError = 0
	activeInputs.camAimYaw = 0
	currentAimTurnIntent = 0.0
	currentAimPitchIntent = 0.0
end

-- HUD existente de telemetria (oculto cuando el jugador esta desmontado)
local playerGui = player:WaitForChild("PlayerGui")
local hud = playerGui:FindFirstChild("WyvernHUD")
if not hud then
	hud = Instance.new("ScreenGui")
	hud.Name = "WyvernHUD"
	hud.ResetOnSpawn = false
	hud.Parent = playerGui
end
hud.Enabled = false

local panel = hud:FindFirstChild("ControlsPanel")
if not panel then
	panel = Instance.new("Frame")
	panel.Name = "ControlsPanel"
	panel.Size = UDim2.new(0, 320, 0, 170)
	panel.Position = UDim2.new(0, 20, 0, 20)
	panel.BackgroundColor3 = Color3.fromRGB(20, 20, 25)
	panel.BackgroundTransparency = 0.35
	panel.BorderSizePixel = 0
	panel.Parent = hud

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = panel

	local label = Instance.new("TextLabel")
	label.Name = "InfoLabel"
	label.Size = UDim2.new(1, -20, 1, -20)
	label.Position = UDim2.new(0, 10, 0, 10)
	label.BackgroundTransparency = 1
	label.TextColor3 = Color3.fromRGB(240, 240, 245)
	label.TextSize = 13
	label.Font = Enum.Font.GothamMedium
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextYAlignment = Enum.TextYAlignment.Top
	label.RichText = true
	label.Parent = panel
end

local function isGroundedState(root)
	if not root then return false end
	local state = root:GetAttribute("Wyvern_MotionState")
	return state == "GROUNDED_IDLE" or state == "GROUNDED_RUN" or state == "GROUND_RECOVERY"
end

local function syncInputToServer()
	if not inputSessionActive or activeSessionId <= 0 then return end
	local authorized, sid = isAuthorizedMounted()
	if not authorized or sid ~= activeSessionId then return end

	local root = getDTRoot()
	local onGround = isGroundedState(root)
	flightInputRemote:FireServer({
		sessionId = activeSessionId,
		forward = activeInputs.forward,
		turn = activeInputs.turn,
		vertical = activeInputs.vertical,
		boost = activeInputs.boost,
		aimTurn = onGround and 0 or currentAimTurnIntent,
		aimPitch = onGround and 0 or currentAimPitchIntent,
		aimYawError = onGround and 0 or activeInputs.aimYawError,
		aimPitchError = onGround and 0 or activeInputs.aimPitchError,
		camAimYaw = activeInputs.camAimYaw,
	})
end

local function readKeyboardInputs()
	local forward = 0
	local turn = 0
	local vertical = 0

	if UserInputService:IsKeyDown(Enum.KeyCode.W) then forward += 1 end
	if UserInputService:IsKeyDown(Enum.KeyCode.S) then forward -= 1 end
	if UserInputService:IsKeyDown(Enum.KeyCode.D) then turn += 1 end
	if UserInputService:IsKeyDown(Enum.KeyCode.A) then turn -= 1 end
	if UserInputService:IsKeyDown(Enum.KeyCode.Space) then vertical += 1 end
	if UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) or UserInputService:IsKeyDown(Enum.KeyCode.RightControl) then
		vertical -= 1
	end

	local boost = UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) or UserInputService:IsKeyDown(Enum.KeyCode.RightShift)

	local ovF = player:GetAttribute("InputOverride_Forward")
	if ovF ~= nil then forward = tonumber(ovF) or 0 end
	local ovT = player:GetAttribute("InputOverride_Turn")
	if ovT ~= nil then turn = tonumber(ovT) or 0 end
	local ovV = player:GetAttribute("InputOverride_Vertical")
	if ovV ~= nil then vertical = tonumber(ovV) or 0 end
	local ovB = player:GetAttribute("InputOverride_Boost")
	if ovB ~= nil then boost = (ovB == true) end

	if forward ~= activeInputs.forward or turn ~= activeInputs.turn or vertical ~= activeInputs.vertical or boost ~= activeInputs.boost then
		activeInputs.forward = forward
		activeInputs.turn = turn
		activeInputs.vertical = vertical
		activeInputs.boost = boost
		syncInputToServer()
	end
end

local function handleMountedAction(actionName, inputState, _inputObject)
	if not inputSessionActive or not isAuthorizedMounted() then
		return Enum.ContextActionResult.Pass
	end

	if actionName == ACTION_NAMES.Dismount then
		if inputState == Enum.UserInputState.Begin then
			local now = os.clock()
			if now - lastDismountReqClock >= 0.25 then
				lastDismountReqClock = now
				dismountRemote:FireServer({ sessionId = activeSessionId })
			end
		end
		return Enum.ContextActionResult.Sink
	end

	if actionName == ACTION_NAMES.Reset then
		if inputState == Enum.UserInputState.Begin then
			resetRemote:FireServer({ sessionId = activeSessionId })
		end
		return Enum.ContextActionResult.Sink
	end

	readKeyboardInputs()
	-- Sink estricto: evita que Space active el salto de Humanoid mientras despega o asciende el wyvern
	return Enum.ContextActionResult.Sink
end

local function unbindMountedActions()
	for _, actionName in pairs(ACTION_NAMES) do
		ContextActionService:UnbindAction(actionName)
	end
end

local function bindMountedActions()
	unbindMountedActions()
	ContextActionService:BindActionAtPriority(ACTION_NAMES.Forward, handleMountedAction, false, MOUNTED_ACTION_PRIORITY, Enum.KeyCode.W, Enum.KeyCode.S)
	ContextActionService:BindActionAtPriority(ACTION_NAMES.Turn, handleMountedAction, false, MOUNTED_ACTION_PRIORITY, Enum.KeyCode.A, Enum.KeyCode.D)
	ContextActionService:BindActionAtPriority(ACTION_NAMES.Vertical, handleMountedAction, false, MOUNTED_ACTION_PRIORITY, Enum.KeyCode.Space, Enum.KeyCode.LeftControl, Enum.KeyCode.RightControl)
	ContextActionService:BindActionAtPriority(ACTION_NAMES.Boost, handleMountedAction, false, MOUNTED_ACTION_PRIORITY, Enum.KeyCode.LeftShift, Enum.KeyCode.RightShift)
	ContextActionService:BindActionAtPriority(ACTION_NAMES.Dismount, handleMountedAction, false, MOUNTED_ACTION_PRIORITY, Enum.KeyCode.X)
	ContextActionService:BindActionAtPriority(ACTION_NAMES.Reset, handleMountedAction, false, MOUNTED_ACTION_PRIORITY, Enum.KeyCode.R)
end

local exitMountedInputs

local function stepMountedInputs(dt)
	local authorized, sid = isAuthorizedMounted()
	if not authorized or not inputSessionActive or sid ~= activeSessionId then
		exitMountedInputs("auth_lost_in_step")
		return
	end

	local dtRoot = getDTRoot()
	if not dtRoot then
		exitMountedInputs("missing_root")
		return
	end

	readKeyboardInputs()

	local currentClock = os.clock()
	local motion = dtRoot:GetAttribute("Wyvern_MotionState") or "FLIGHT"
	local flightState = dtRoot:GetAttribute("Flight_State") or "CRUISE"
	local onGround = motion == "GROUNDED_IDLE" or motion == "GROUNDED_RUN" or motion == "GROUND_RECOVERY"
	local canLand = dtRoot:GetAttribute("Wyvern_CanLand") == true

	local controlsMessage
	if currentClock < feedbackExpireClock and feedbackText ~= "" then
		controlsMessage = feedbackText
	elseif onGround then
		controlsMessage = "<font color='#A8D8B9'><b>Modo Terrestre:</b></font> W trote | Shift sprint | A/D girar | Espacio despegar | X desmontar"
	elseif flightState == "HOVER" then
		controlsMessage = "<font color='#8ECAE6'><b>Hover Estable:</b></font> W avanzar | Espacio/Ctrl subir/bajar | A/D girar"
	elseif canLand then
		controlsMessage = "<font color='#FFD166'><b>Aproximacion:</b></font> Desciende suave con Ctrl u orientacion para posarte"
	else
		controlsMessage = "W/S avanzar/frenar | A/D alabeo | Espacio/Ctrl subir/bajar | Raton orientar"
	end

	local wyvernForward = dtRoot.CFrame.LookVector
	local aimDir = FlightAimState:GetAimDirection()

	local wfHoriz = Vector3.new(wyvernForward.X, 0, wyvernForward.Z)
	local aimHoriz = Vector3.new(aimDir.X, 0, aimDir.Z)
	local yawAimErrorDeg = 0.0
	local camAimYawDeg = 0.0
	local dragonYaw = 0.0

	if wfHoriz.Magnitude > 0.001 and aimHoriz.Magnitude > 0.001 then
		local wfUnit = wfHoriz.Unit
		local aimUnit = aimHoriz.Unit
		dragonYaw = math.atan2(-wfUnit.X, -wfUnit.Z)
		local dot = math.clamp(wfUnit:Dot(aimUnit), -1, 1)
		local crossY = wfUnit.Z * aimUnit.X - wfUnit.X * aimUnit.Z
		yawAimErrorDeg = math.deg(math.atan2(crossY, dot))
		camAimYawDeg = math.deg(math.atan2(-aimUnit.X, -aimUnit.Z))
	end

	local wyvernPitchRad = math.asin(math.clamp(wyvernForward.Y, -0.999, 0.999))
	local aimPitchRad = math.asin(math.clamp(aimDir.Y, -0.999, 0.999))
	local pitchAimErrorDeg = math.deg(aimPitchRad - wyvernPitchRad)

	local targetAimTurn = 0.0
	local absYawErr = math.abs(yawAimErrorDeg)
	if absYawErr > WyvernFlightConfig.AimTurnDeadzone then
		local deadzone = WyvernFlightConfig.AimTurnDeadzone
		local maxErr = WyvernFlightConfig.AimMaxYawError
		local frac = math.clamp((absYawErr - deadzone) / (maxErr - deadzone), 0, 1)
		targetAimTurn = (yawAimErrorDeg > 0 and -1 or 1) * frac * WyvernFlightConfig.AimTurnStrength
	else
		FlightAimState:SoftAlignWithDragon(dragonYaw, 1.0 - math.exp(-2.0 * dt))
	end

	if math.abs(activeInputs.turn) > 0.05 then
		FlightAimState:SoftAlignWithDragon(dragonYaw, 1.0 - math.exp(-8.0 * dt))
	end

	local aimTurnAlpha = 1.0 - math.exp(-WyvernFlightConfig.AimTurnResponse * dt)
	currentAimTurnIntent = currentAimTurnIntent + (targetAimTurn - currentAimTurnIntent) * aimTurnAlpha

	local targetAimPitch = 0.0
	local absPitchErr = math.abs(pitchAimErrorDeg)
	if absPitchErr > WyvernFlightConfig.AimPitchDeadzone then
		local deadzone = WyvernFlightConfig.AimPitchDeadzone
		local maxErr = WyvernFlightConfig.AimMaxPitchError
		local frac = math.clamp((absPitchErr - deadzone) / (maxErr - deadzone), 0, 1)
		targetAimPitch = (pitchAimErrorDeg > 0 and 1 or -1) * frac * WyvernFlightConfig.AimPitchStrength
	end

	local aimPitchAlpha = 1.0 - math.exp(-WyvernFlightConfig.AimTurnResponse * dt)
	currentAimPitchIntent = currentAimPitchIntent + (targetAimPitch - currentAimPitchIntent) * aimPitchAlpha

	activeInputs.aimTurn = onGround and 0 or currentAimTurnIntent
	activeInputs.aimPitch = onGround and 0 or currentAimPitchIntent
	activeInputs.aimYawError = onGround and 0 or yawAimErrorDeg
	activeInputs.aimPitchError = onGround and 0 or pitchAimErrorDeg
	activeInputs.camAimYaw = camAimYawDeg

	if currentClock - lastSync >= syncInterval then
		lastSync = currentClock
		syncInputToServer()
	end

	if (currentClock - lastAimLogClock >= 0.15) and (math.abs(currentAimTurnIntent) > 0.01 or math.abs(currentAimPitchIntent) > 0.01 or absYawErr > 1.0) then
		lastAimLogClock = currentClock
		print(string.format("[CLIENT AIM] aimTurn: %+5.2f | aimPitch: %+5.2f | yawErr: %+5.1f° | pitchErr: %+5.1f° | camYaw: %+5.1f°",
			currentAimTurnIntent, currentAimPitchIntent, yawAimErrorDeg, pitchAimErrorDeg, camAimYawDeg))
	end

	local label = panel and panel:FindFirstChild("InfoLabel")
	if label then
		local speed = dtRoot:GetAttribute("Flight_Speed") or 0
		local state = dtRoot:GetAttribute("Flight_State") or "CRUISE"
		local roll = dtRoot:GetAttribute("Flight_CurrentRoll") or 0
		local pitch = dtRoot:GetAttribute("Flight_Pitch") or 0
		local yawRate = dtRoot:GetAttribute("Flight_YawRate") or 0
		local boostStage = dtRoot:GetAttribute("Flight_BoostStage") or "NORMAL"
		local boostCool = dtRoot:GetAttribute("Flight_BoostCooldown") or 0

		local boostStatusText
		if boostStage == "START" or boostStage == "ACCELERATING" or boostStage == "SUSTAIN" then
			boostStatusText = string.format("<font color='#FF5533'><b>BOOST ACTIVO [%s]</b></font>", boostStage)
		elseif boostStage == "RELEASE" or boostStage == "RECOVERY" then
			boostStatusText = string.format("<font color='#FFAA33'>Recuperando... (%.1fs)</font>", boostCool)
		else
			boostStatusText = "<font color='#55FF55'>Boost Listo [Shift]</font>"
		end

		label.Text = string.format(
			"<b>WYVERN FLIGHT V2 (V032)</b>\n" ..
			"Estado: <font color='#FFAA00'><b>%s</b></font> | Vel: <b>%.1f</b> studs/s\n" ..
			"Cabeceo: <b>%+.1f°</b> | Alabeo: <b>%+.1f°</b> | Giro: <b>%+.1f°/s</b>\n" ..
			"Aim: <b>%+.1f°</b> err | TurnIntent: <b>%+.2f</b>\n" ..
			"%s\n" ..
			"<font color='#AAAAAA'>%s</font>",
			state, speed, pitch, roll, yawRate, yawAimErrorDeg, currentAimTurnIntent, boostStatusText, controlsMessage
		)
	end
end

local function unbindInputRenderStep()
	if renderStepBound then
		renderStepBound = false
		pcall(function()
			RunService:UnbindFromRenderStep(INPUT_RENDER_STEP_NAME)
		end)
	end
end

local function enterMountedInputs(sessionId)
	if inputSessionActive and activeSessionId == sessionId then
		return
	end
	disconnectList(sessionConns)
	unbindInputRenderStep()

	inputSessionActive = true
	activeSessionId = sessionId
	lastSync = 0
	lastDismountReqClock = 0
	feedbackText = ""
	feedbackExpireClock = 0
	clearActiveInputs()

	hud.Enabled = true
	bindMountedActions()

	table.insert(sessionConns, player.AttributeChanged:Connect(function(attr)
		if inputSessionActive and string.sub(attr, 1, 14) == "InputOverride_" then
			readKeyboardInputs()
		end
	end))

	table.insert(sessionConns, dismountRemote.OnClientEvent:Connect(function(payload)
		if type(payload) ~= "table" then return end
		if payload.accepted == false then
			feedbackText = "<font color='#FF7B7B'><b>Aterriza en suelo seguro para desmontar [X]</b></font>"
			feedbackExpireClock = os.clock() + 2.0
		end
	end))

	renderStepBound = true
	RunService:BindToRenderStep(INPUT_RENDER_STEP_NAME, Enum.RenderPriority.Input.Value + 1, stepMountedInputs)
end

exitMountedInputs = function(_reason)
	inputSessionActive = false
	activeSessionId = 0
	feedbackText = ""
	feedbackExpireClock = 0
	unbindInputRenderStep()
	unbindMountedActions()
	disconnectList(sessionConns)
	clearActiveInputs()
	if hud then
		hud.Enabled = false
	end
end

local function reconcileMountInputs()
	local authorized, sid = isAuthorizedMounted()
	if authorized then
		enterMountedInputs(sid)
	else
		exitMountedInputs("reconcile_unmounted")
	end
end

local observedWyvern = nil
local wyvernConns = {}

local function bindRootWatchers()
	local root = getDTRoot()
	if not root then
		observedRoot = nil
		disconnectList(rootConns)
		exitMountedInputs("root_missing")
		return
	end
	if root ~= observedRoot then
		disconnectList(rootConns)
		observedRoot = root
		table.insert(rootConns, root:GetAttributeChangedSignal("Wyvern_MountState"):Connect(reconcileMountInputs))
		table.insert(rootConns, root:GetAttributeChangedSignal("Wyvern_RiderUserId"):Connect(reconcileMountInputs))
		table.insert(rootConns, root:GetAttributeChangedSignal("Wyvern_MountSessionId"):Connect(reconcileMountInputs))
		table.insert(rootConns, root.AncestryChanged:Connect(function()
			if not root:IsDescendantOf(Workspace) then
				observedRoot = nil
				disconnectList(rootConns)
				exitMountedInputs("root_removed")
			end
		end))
	end
	reconcileMountInputs()
end

local function observeWyvern()
	local wyv = Workspace:FindFirstChild("wyvernfbx") or Workspace:FindFirstChild("DragonTierraRoblox")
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
			exitMountedInputs("local_humanoid_died")
		end))
		table.insert(charConns, hum:GetPropertyChangedSignal("SeatPart"):Connect(function()
			observeWyvern()
		end))
	end
	table.insert(charConns, char.AncestryChanged:Connect(function()
		if not char:IsDescendantOf(Workspace) then
			exitMountedInputs("local_char_removed")
		end
	end))
end

player.CharacterAdded:Connect(function(char)
	exitMountedInputs("character_added")
	bindCharacterWatchers(char)
	task.defer(observeWyvern)
end)

player.CharacterRemoving:Connect(function()
	disconnectList(charConns)
	exitMountedInputs("character_removing")
end)

player:GetAttributeChangedSignal("WyvernMounted"):Connect(observeWyvern)
player:GetAttributeChangedSignal("WyvernMountSessionId"):Connect(observeWyvern)

Workspace.ChildAdded:Connect(function(child)
	if child.Name == "wyvernfbx" or child.Name == "DragonTierraRoblox" then
		task.defer(observeWyvern)
	end
end)

if player.Character then
	bindCharacterWatchers(player.Character)
end
observeWyvern()
task.spawn(function()
	local w = Workspace:FindFirstChild("wyvernfbx") or Workspace:WaitForChild("wyvernfbx", 10)
	if w then
		w:WaitForChild("DT_Root", 10)
		observeWyvern()
	end
end)

print("[Input V2] Hybrid Mount V031 listo (desmontado: WASD/Space exclusivos del jugador).")
