-- WyvernInput.lua
-- Captura exclusiva de entradas del jugador montado (CAS Default+50 Sink), compatibilidad FlightAimState y HUD V040.

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local wyvV040 = ReplicatedStorage:WaitForChild("WyvernV040")
local Config = require(wyvV040.Config.WyvernV040Config)
local DragonAttributes = require(wyvV040.Shared.DragonAttributes)

local legacyV2 = ReplicatedStorage:WaitForChild("WyvernFlightV2")
local LegacyConfig = require(legacyV2:WaitForChild("Config"):WaitForChild("WyvernFlightConfig"))
local FlightAimState = require(legacyV2:WaitForChild("FlightAimState"))

local WyvernInput = {}
WyvernInput.__index = WyvernInput

local MOUNTED_PRIORITY = Enum.ContextActionPriority.Default.Value + 50
local ACTION_NAMES = {
	Forward = "WyvernV040_Forward",
	Turn = "WyvernV040_Turn",
	Vertical = "WyvernV040_Vertical",
	Boost = "WyvernV040_Boost",
	Dismount = "WyvernV040_Dismount",
	Reset = "WyvernV040_Reset",
}

function WyvernInput.new(remotes)
	local self = setmetatable({}, WyvernInput)
	self.player = Players.LocalPlayer
	self.remotes = remotes

	self.active = false
	self.sessionId = 0
	self.dtRoot = nil
	self.cfg = Config
	self.lastSync = 0
	self.syncInterval = 1 / Config.InputSendHz
	self.lastDismountClock = 0
	self.feedbackText = ""
	self.feedbackUntil = 0
	self.conns = {}
	self.renderBound = false

	self.currentAimTurn = 0.0
	self.currentAimPitch = 0.0
	self.inputs = {
		forward = 0,
		turn = 0,
		vertical = 0,
		boost = false,
		aimTurn = 0,
		aimPitch = 0,
	}

	self:_ensureHud()
	return self
end

function WyvernInput:_ensureHud()
	local pg = self.player:WaitForChild("PlayerGui")
	local hud = pg:FindFirstChild("WyvernHUD_V040")
	if not hud then
		hud = Instance.new("ScreenGui")
		hud.Name = "WyvernHUD_V040"
		hud.ResetOnSpawn = false
		hud.Enabled = false
		hud.Parent = pg

		local panel = Instance.new("Frame")
		panel.Name = "ControlsPanel"
		panel.Size = UDim2.new(0, 340, 0, 175)
		panel.Position = UDim2.new(0, 20, 0, 20)
		panel.BackgroundColor3 = Color3.fromRGB(16, 20, 26)
		panel.BackgroundTransparency = 0.30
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
		label.TextColor3 = Color3.fromRGB(240, 244, 248)
		label.TextSize = 13
		label.Font = Enum.Font.GothamMedium
		label.TextXAlignment = Enum.TextXAlignment.Left
		label.TextYAlignment = Enum.TextYAlignment.Top
		label.RichText = true
		label.Parent = panel
	end
	hud.Enabled = false
	self.hud = hud
	self.infoLabel = hud.ControlsPanel.InfoLabel
end

function WyvernInput:_clearInputs()
	self.inputs.forward = 0
	self.inputs.turn = 0
	self.inputs.vertical = 0
	self.inputs.boost = false
	self.inputs.aimTurn = 0
	self.inputs.aimPitch = 0
	self.currentAimTurn = 0.0
	self.currentAimPitch = 0.0
end

function WyvernInput:_isGrounded(dtRoot)
	if not dtRoot then return true end
	local ms = dtRoot:GetAttribute(DragonAttributes.MotionState)
	return ms == "GROUNDED_IDLE" or ms == "GROUNDED_RUN" or ms == "GROUND_RECOVERY"
end

function WyvernInput:_readKeyboard()
	local f, t, v = 0, 0, 0
	if UserInputService:IsKeyDown(Enum.KeyCode.W) then f += 1 end
	if UserInputService:IsKeyDown(Enum.KeyCode.S) then f -= 1 end
	if UserInputService:IsKeyDown(Enum.KeyCode.D) then t += 1 end
	if UserInputService:IsKeyDown(Enum.KeyCode.A) then t -= 1 end
	if UserInputService:IsKeyDown(Enum.KeyCode.Space) then v += 1 end
	if UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) or UserInputService:IsKeyDown(Enum.KeyCode.RightControl) then
		v -= 1
	end
	local b = UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) or UserInputService:IsKeyDown(Enum.KeyCode.RightShift)

	local ovF = self.player:GetAttribute("InputOverride_Forward")
	if ovF == nil and self.dtRoot then ovF = self.dtRoot:GetAttribute("Wyvern_TestInputForward") end
	if ovF ~= nil then f = tonumber(ovF) or 0 end
	local ovT = self.player:GetAttribute("InputOverride_Turn")
	if ovT == nil and self.dtRoot then ovT = self.dtRoot:GetAttribute("Wyvern_TestInputTurn") end
	if ovT ~= nil then t = tonumber(ovT) or 0 end
	local ovV = self.player:GetAttribute("InputOverride_Vertical")
	if ovV == nil and self.dtRoot then ovV = self.dtRoot:GetAttribute("Wyvern_TestInputVertical") end
	if ovV ~= nil then v = tonumber(ovV) or 0 end
	local ovB = self.player:GetAttribute("InputOverride_Boost")
	if ovB == nil and self.dtRoot then ovB = self.dtRoot:GetAttribute("Wyvern_TestInputBoost") end
	if ovB ~= nil then b = (ovB == true) end

	self.inputs.forward = f
	self.inputs.turn = t
	self.inputs.vertical = v
	self.inputs.boost = b
end

function WyvernInput:_bindActions()
	self:_unbindActions()
	local function onAction(actionName, state, _obj)
		if not self.active then return Enum.ContextActionResult.Pass end
		if actionName == ACTION_NAMES.Dismount then
			if state == Enum.UserInputState.Begin then
				local now = os.clock()
				if now - self.lastDismountClock >= 0.25 then
					self.lastDismountClock = now
					self.remotes.DismountRequest:FireServer({ sessionId = self.sessionId })
				end
			end
			return Enum.ContextActionResult.Sink
		elseif actionName == ACTION_NAMES.Reset then
			if state == Enum.UserInputState.Begin then
				self.remotes.ResetCommand:FireServer({ sessionId = self.sessionId })
			end
			return Enum.ContextActionResult.Sink
		end
		self:_readKeyboard()
		return Enum.ContextActionResult.Sink
	end

	ContextActionService:BindActionAtPriority(ACTION_NAMES.Forward, onAction, false, MOUNTED_PRIORITY, Enum.KeyCode.W, Enum.KeyCode.S)
	ContextActionService:BindActionAtPriority(ACTION_NAMES.Turn, onAction, false, MOUNTED_PRIORITY, Enum.KeyCode.A, Enum.KeyCode.D)
	ContextActionService:BindActionAtPriority(ACTION_NAMES.Vertical, onAction, false, MOUNTED_PRIORITY, Enum.KeyCode.Space, Enum.KeyCode.LeftControl, Enum.KeyCode.RightControl)
	ContextActionService:BindActionAtPriority(ACTION_NAMES.Boost, onAction, false, MOUNTED_PRIORITY, Enum.KeyCode.LeftShift, Enum.KeyCode.RightShift)
	ContextActionService:BindActionAtPriority(ACTION_NAMES.Dismount, onAction, false, MOUNTED_PRIORITY, Enum.KeyCode.X)
	ContextActionService:BindActionAtPriority(ACTION_NAMES.Reset, onAction, false, MOUNTED_PRIORITY, Enum.KeyCode.R)
end

function WyvernInput:_unbindActions()
	for _, nm in pairs(ACTION_NAMES) do
		ContextActionService:UnbindAction(nm)
	end
end

function WyvernInput:GetInputs()
	return self.inputs
end

function WyvernInput:Step(dt)
	if not self.active or not self.dtRoot or not self.dtRoot.Parent then return end
	dt = math.clamp(dt, 0.001, 0.1)
	self:_readKeyboard()

	local dtRoot = self.dtRoot
	local onGround = self:_isGrounded(dtRoot)
	local fwd = dtRoot.CFrame.LookVector
	local aimDir = FlightAimState:GetAimDirection()

	local wfH = Vector3.new(fwd.X, 0, fwd.Z)
	local aimH = Vector3.new(aimDir.X, 0, aimDir.Z)
	local yawErrDeg = 0.0
	local dragonYaw = 0.0
	if wfH.Magnitude > 1e-3 and aimH.Magnitude > 1e-3 then
		local wfU = wfH.Unit
		local aimU = aimH.Unit
		dragonYaw = math.atan2(-wfU.X, -wfU.Z)
		local dot = math.clamp(wfU:Dot(aimU), -1, 1)
		local crossY = wfU.Z * aimU.X - wfU.X * aimU.Z
		yawErrDeg = math.deg(math.atan2(crossY, dot))
	end

	local dragonPitch = math.asin(math.clamp(fwd.Y, -0.999, 0.999))
	local aimPitch = math.asin(math.clamp(aimDir.Y, -0.999, 0.999))
	local pitchErrDeg = math.deg(aimPitch - dragonPitch)

	local targetAimTurn = 0.0
	if math.abs(yawErrDeg) > LegacyConfig.AimTurnDeadzone then
		local frac = math.clamp((math.abs(yawErrDeg) - LegacyConfig.AimTurnDeadzone) / (LegacyConfig.AimMaxYawError - LegacyConfig.AimTurnDeadzone), 0, 1)
		targetAimTurn = (yawErrDeg > 0 and -1 or 1) * frac * LegacyConfig.AimTurnStrength
	else
		FlightAimState:SoftAlignWithDragon(dragonYaw, 1.0 - math.exp(-2.0 * dt))
	end
	if math.abs(self.inputs.turn) > 0.05 then
		FlightAimState:SoftAlignWithDragon(dragonYaw, 1.0 - math.exp(-8.0 * dt))
	end

	local alpha = 1.0 - math.exp(-LegacyConfig.AimTurnResponse * dt)
	self.currentAimTurn += (targetAimTurn - self.currentAimTurn) * alpha

	local targetAimPitch = 0.0
	if math.abs(pitchErrDeg) > LegacyConfig.AimPitchDeadzone then
		local frac = math.clamp((math.abs(pitchErrDeg) - LegacyConfig.AimPitchDeadzone) / (LegacyConfig.AimMaxPitchError - LegacyConfig.AimPitchDeadzone), 0, 1)
		targetAimPitch = (pitchErrDeg > 0 and 1 or -1) * frac * LegacyConfig.AimPitchStrength
	end
	self.currentAimPitch += (targetAimPitch - self.currentAimPitch) * alpha

	self.inputs.aimTurn = onGround and 0 or self.currentAimTurn
	self.inputs.aimPitch = onGround and 0 or self.currentAimPitch

	local cfg = self.cfg or Config
	local mode = dtRoot:GetAttribute(DragonAttributes.PhysicsAuthorityMode) or cfg.PhysicsAuthorityMode
	local now = os.clock()
	if mode == "Server" and (now - self.lastSync >= self.syncInterval) then
		self.lastSync = now
		self.remotes.FlightInput:FireServer({
			sessionId = self.sessionId,
			forward = self.inputs.forward,
			turn = self.inputs.turn,
			vertical = self.inputs.vertical,
			boost = self.inputs.boost,
			aimTurn = self.inputs.aimTurn,
			aimPitch = self.inputs.aimPitch,
		})
	end

	if self.infoLabel then
		local fState = dtRoot:GetAttribute(DragonAttributes.FlightState) or "IDLE"
		local spd = dtRoot:GetAttribute(DragonAttributes.FlightSpeed) or 0
		local diveSpd = dtRoot:GetAttribute(DragonAttributes.FlightDiveSpeed) or 0
		local roll = dtRoot:GetAttribute(DragonAttributes.FlightRoll) or 0
		local pitch = dtRoot:GetAttribute(DragonAttributes.FlightPitch) or 0
		local boostStage = dtRoot:GetAttribute(DragonAttributes.FlightBoostStage) or "NORMAL"
		local boostCool = dtRoot:GetAttribute(DragonAttributes.FlightBoostCooldown) or 0
		local canLand = dtRoot:GetAttribute(DragonAttributes.CanLand) == true

		local boostTxt
		if boostStage == "START" or boostStage == "ACCELERATING" or boostStage == "SUSTAIN" then
			boostTxt = string.format("<font color='#FF6644'><b>BOOST [%s]</b></font>", boostStage)
		elseif boostStage == "RELEASE" or boostStage == "RECOVERY" then
			boostTxt = string.format("<font color='#FFB84D'>Recargando boost (%.1fs)</font>", boostCool)
		else
			boostTxt = "<font color='#6EEB83'>Boost Listo [Shift]</font>"
		end

		local hint
		if now < self.feedbackUntil and self.feedbackText ~= "" then
			hint = self.feedbackText
		elseif onGround then
			hint = "<font color='#A8D8B9'>Tierra:</font> W trote | Shift sprint | A/D giro | Space despegar | X desmontar"
		elseif fState == "HOVER" then
			hint = "<font color='#8ECAE6'>Hover:</font> W avanzar | Space/Ctrl altura | A/D girar"
		elseif canLand then
			hint = "<font color='#FFD166'>Cerca del suelo:</font> Pica -25° o frena (S/soltar W) para posarte"
		else
			hint = "W/S avanzar/frenar | A/D alabeo | Space/Ctrl subir/bajar | R reset"
		end

		local title = string.upper((cfg and cfg.DisplayName) or "WYVERN")
		self.infoLabel.Text = string.format(
			"<b>%s [%s]</b>\nEstado: <font color='#FFAA00'><b>%s</b></font> | Vel: <b>%.1f</b> (Dive +%.1f)\nPitch: <b>%+.1f°</b> | Roll: <b>%+.1f°</b> | Mode: <b>%s</b>\n%s\n<font color='#B8C4D0'>%s</font>",
			title,
			mode == "ClientDelegated" and "CONFIG B: CLIENT" or "CONFIG A: SERVER",
			fState, spd, diveSpd, pitch, roll, dtRoot:GetAttribute(DragonAttributes.MotionState) or "-", boostTxt, hint
		)
	end
end

function WyvernInput:Enter(sessionId, dtRoot, profileCfg)
	if self.active and self.sessionId == sessionId and self.dtRoot == dtRoot then return end
	self:Exit()
	self.active = true
	self.sessionId = sessionId
	self.dtRoot = dtRoot
	self.cfg = profileCfg or Config
	self.syncInterval = 1 / ((self.cfg and self.cfg.InputSendHz) or Config.InputSendHz)
	self.lastSync = 0
	self:_clearInputs()
	self.hud.Enabled = true
	self:_bindActions()

	table.insert(self.conns, self.remotes.DismountRequest.OnClientEvent:Connect(function(payload)
		if type(payload) == "table" and payload.accepted == false then
			self.feedbackText = "<font color='#FF7B7B'><b>Aterriza en suelo seguro para desmontar [X]</b></font>"
			self.feedbackUntil = os.clock() + 2.0
		end
	end))

	local ch = self.player.Character
	local rHum = ch and ch:FindFirstChildOfClass("Humanoid")
	if rHum then
		pcall(function()
			rHum:SetStateEnabled(Enum.HumanoidStateType.Jumping, false)
		end)
		rHum.Sit = true
		table.insert(self.conns, rHum:GetPropertyChangedSignal("Sit"):Connect(function()
			if self.active and not rHum.Sit then
				rHum.Jump = false
				rHum.Sit = true
			end
		end))
	end

	if not self.renderBound then
		self.renderBound = true
		RunService:BindToRenderStep("WyvernInputV040", Enum.RenderPriority.Input.Value + 1, function(dt)
			self:Step(dt)
		end)
	end
end

function WyvernInput:Exit()
	self.active = false
	self.sessionId = 0
	self.dtRoot = nil
	if self.renderBound then
		self.renderBound = false
		pcall(function() RunService:UnbindFromRenderStep("WyvernInputV040") end)
	end
	self:_unbindActions()
	for i = #self.conns, 1, -1 do
		local c = self.conns[i]
		self.conns[i] = nil
		if c and c.Connected then c:Disconnect() end
	end
	self:_clearInputs()
	local ch = self.player.Character
	local rHum = ch and ch:FindFirstChildOfClass("Humanoid")
	if rHum then
		rHum.Sit = false
		pcall(function()
			rHum:SetStateEnabled(Enum.HumanoidStateType.Jumping, true)
		end)
	end
	if self.hud then self.hud.Enabled = false end
end

return WyvernInput
