-- DragonAnimations.lua
-- Controlador visual de animaciones sobre AnimationController.Animator del rig visual.
-- Conserva exclusivamente Idle2, Run y FlightLoop y queda extensible para futuras pistas (FlyIdle/Flap/Glide/Dive/IK).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local wyvV040 = ReplicatedStorage:WaitForChild("WyvernV040")
local DragonAttributes = require(wyvV040.Shared.DragonAttributes)

local DragonAnimations = {}
DragonAnimations.__index = DragonAnimations

local STATE_TO_TRACK = {
	GROUNDED_IDLE = "Idle2",
	GROUNDED_RUN = "Run",
	GROUND_RECOVERY = "Run",
	TAKEOFF = "FlightLoop",
	FLIGHT = "FlightLoop",
}

function DragonAnimations.new(config, dragonRig, dtRoot)
	local self = setmetatable({}, DragonAnimations)
	self.cfg = config
	self.rig = dragonRig
	self.dtRoot = dtRoot
	self.tracks = {}
	self.currentName = nil
	self.animInstances = {}

	local animCtrl = dragonRig:FindFirstChildOfClass("AnimationController")
	local animator = animCtrl and animCtrl:FindFirstChildOfClass("Animator")
	assert(animator, "[DragonAnimations V040] Falta AnimationController/Animator en WyvernVisualRig")
	self.animator = animator

	self:_preloadCoreTracks()
	return self
end

function DragonAnimations:_loadTrack(key, animId, priority)
	local folder = self.rig:FindFirstChild("Animations")
	local existing = folder and folder:FindFirstChild(key)
	local animObj
	if existing and existing:IsA("Animation") and existing.AnimationId ~= "" then
		animObj = existing
	else
		animObj = Instance.new("Animation")
		animObj.Name = "WyvernV040_" .. key
		animObj.AnimationId = animId
		animObj.Parent = self.rig
		table.insert(self.animInstances, animObj)
	end

	local ok, track = pcall(function()
		return self.animator:LoadAnimation(animObj)
	end)
	if ok and track then
		track.Looped = true
		track.Priority = priority
		track:Play(0, 0, 1)
		track:AdjustWeight(0, 0)
		self.tracks[key] = track
	else
		warn("[DragonAnimations V040] No pudo cargar track " .. key .. ": " .. tostring(track))
	end
end

function DragonAnimations:_preloadCoreTracks()
	self:_loadTrack("Idle2", self.cfg.Animations.Idle2, Enum.AnimationPriority.Idle)
	self:_loadTrack("Run", self.cfg.Animations.Run, Enum.AnimationPriority.Movement)
	self:_loadTrack("FlightLoop", self.cfg.Animations.FlightLoop, Enum.AnimationPriority.Movement)
	self:_selectTrack("Idle2", 0.05)
end

local function fadeDuration(fromTrack, toTrack)
	if fromTrack == "FlightLoop" and toTrack == "Run" then
		return 0.28
	elseif fromTrack == "FlightLoop" and toTrack == "Idle2" then
		return 0.34
	elseif (fromTrack == "Idle2" or fromTrack == "Run") and toTrack == "FlightLoop" then
		return 0.22
	end
	return 0.22
end

function DragonAnimations:_selectTrack(targetName, forcedFade)
	if targetName == self.currentName then return end
	local incoming = self.tracks[targetName]
	if not incoming then return end

	local fade = forcedFade or fadeDuration(self.currentName, targetName)
	if self.currentName and self.tracks[self.currentName] then
		self.tracks[self.currentName]:AdjustWeight(0, fade)
	end
	if not incoming.IsPlaying then
		incoming:Play(fade, 1, 1)
	else
		incoming:AdjustWeight(1, fade)
	end
	self.currentName = targetName
	if self.dtRoot and self.dtRoot.Parent then
		self.dtRoot:SetAttribute(DragonAttributes.ClientAnimation, targetName)
	end
end

function DragonAnimations:Update(motionState, horizSpeed, airSpeed, isBoosting, isLocalRider)
	local wanted = STATE_TO_TRACK[motionState] or "FlightLoop"
	self:_selectTrack(wanted)

	local activeTrack = self.currentName and self.tracks[self.currentName]
	if activeTrack then
		if self.currentName == "Run" then
			local rate = math.clamp((horizSpeed or 0) / math.max(self.cfg.GroundRunSpeed, 1), 0.35, 1.35)
			if math.abs(activeTrack.Speed - rate) > 0.02 then
				activeTrack:AdjustSpeed(rate)
			end
		elseif self.currentName == "FlightLoop" then
			local targetRate = 1.0
			if isBoosting then
				targetRate = 1.50
			elseif (airSpeed or 0) < 5.0 then
				targetRate = 0.85
			else
				local t = math.clamp((airSpeed or 0) / math.max(self.cfg.MaxSpeed, 1), 0, 1)
				targetRate = 0.88 + t * 0.42
			end
			if math.abs(activeTrack.Speed - targetRate) > 0.02 then
				activeTrack:AdjustSpeed(targetRate)
			end
		elseif math.abs(activeTrack.Speed - 1.0) > 0.02 then
			activeTrack:AdjustSpeed(1.0)
		end
	end

	if isLocalRider and self.dtRoot and self.dtRoot.Parent then
		local runTrack = self.tracks.Run
		if self.currentName == "Run" and runTrack and runTrack.IsPlaying and runTrack.Length > 0 then
			local phase = (runTrack.TimePosition / runTrack.Length) % 1
			self.dtRoot:SetAttribute(DragonAttributes.RunPhaseLocal, phase)
			self.dtRoot:SetAttribute(DragonAttributes.RunPhaseBase, -1)
		elseif self.dtRoot:GetAttribute(DragonAttributes.RunPhaseLocal) ~= -1 then
			self.dtRoot:SetAttribute(DragonAttributes.RunPhaseLocal, -1)
			self.dtRoot:SetAttribute(DragonAttributes.RunPhaseBase, -1)
		end
	end
end

function DragonAnimations:GetActiveTrack()
	return self.currentName and self.tracks[self.currentName] or nil
end

function DragonAnimations:Destroy()
	for _, track in pairs(self.tracks) do
		pcall(function()
			track:Stop(0)
			track:Destroy()
		end)
	end
	table.clear(self.tracks)
	for _, inst in ipairs(self.animInstances) do
		if inst then inst:Destroy() end
	end
	table.clear(self.animInstances)
end

return DragonAnimations
