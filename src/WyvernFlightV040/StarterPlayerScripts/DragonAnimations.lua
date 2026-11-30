-- DragonAnimations.lua
-- V043: Controlador visual de animaciones con reposo base Idle1 + Idle2 ambiental ocasional e integracion IK.

local KeyframeSequenceProvider = game:GetService("KeyframeSequenceProvider")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local wyvV040 = ReplicatedStorage:WaitForChild("WyvernV040")
local DragonAttributes = require(wyvV040.Shared.DragonAttributes)

local DragonAnimations = {}
DragonAnimations.__index = DragonAnimations

-- Cache por KeyframeSequence (no compartido globalmente entre variantes con distintas animaciones locales)
local cachedLocalAnimIds = {}

local STATE_TO_TRACK = {
	GROUNDED_IDLE = "Idle1",
	GROUNDED_RUN = "Run",
	GROUND_RECOVERY = "Run",
	TAKEOFF = "FlightLoop",
	FLIGHT = "FlightLoop",
}

local function findLocalKeyframeSequence(cfg, key)
	local assets = wyvV040:FindFirstChild("Assets")
	if not assets then return nil end

	local kfsName = cfg.LocalKeyframeAssets and cfg.LocalKeyframeAssets[key]
	if type(kfsName) == "string" and kfsName ~= "" then
		local direct = assets:FindFirstChild(kfsName)
		if direct and direct:IsA("KeyframeSequence") then
			return direct
		end
		local deep = assets:FindFirstChild(kfsName, true)
		if deep and deep:IsA("KeyframeSequence") then
			return deep
		end
	end

	if key == "Idle1" then
		local fallback = assets:FindFirstChild("WyvernIdle1")
		if fallback and fallback:IsA("KeyframeSequence") then
			return fallback
		end
	end
	return nil
end

local function resolveAnimId(cfg, key)
	local configured = cfg.Animations and cfg.Animations[key]
	if type(configured) == "string" and configured ~= "" then
		return configured
	end
	local kfs = findLocalKeyframeSequence(cfg, key)
	if kfs then
		if cachedLocalAnimIds[kfs] then
			return cachedLocalAnimIds[kfs]
		end
		local ok, hashId = pcall(function()
			return KeyframeSequenceProvider:RegisterKeyframeSequence(kfs)
		end)
		if ok and type(hashId) == "string" and hashId ~= "" then
			cachedLocalAnimIds[kfs] = hashId
			return hashId
		end
	end
	return nil
end

function DragonAnimations.new(config, dragonRig, dtRoot)
	local self = setmetatable({}, DragonAnimations)
	self.cfg = config
	self.rig = dragonRig
	self.dtRoot = dtRoot
	self.tracks = {}
	self.currentName = nil
	self.animInstances = {}

	self.rng = Random.new()
	self.idlePhase = "IDLE1" -- "IDLE1" | "IDLE2_PRE" | "IDLE2_PLAYING"
	self.idleTimer = 0.0
	self.preTimer = 0.0
	self.idle2StartClock = 0.0
	self.ambientFraction = self.rng:NextNumber()

	local animCtrl = dragonRig:FindFirstChildOfClass("AnimationController")
	local animator = animCtrl and animCtrl:FindFirstChildOfClass("Animator")
	assert(animator, "[DragonAnimations V040] Falta AnimationController/Animator en WyvernVisualRig")
	self.animator = animator

	self:_preloadCoreTracks()
	return self
end

function DragonAnimations:_loadTrack(key, animId, priority, looped)
	local folder = self.rig:FindFirstChild("Animations")
	local existing = folder and folder:FindFirstChild(key)
	local animObj
	if existing and existing:IsA("Animation") and existing.AnimationId ~= "" then
		animObj = existing
	else
		if not animId or animId == "" then
			return
		end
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
		track.Looped = looped
		track.Priority = priority
		track:Play(0, 0, 1)
		track:AdjustWeight(0, 0)
		self.tracks[key] = track
	else
		warn("[DragonAnimations V040] No pudo cargar track " .. key .. ": " .. tostring(track))
	end
end

function DragonAnimations:_preloadCoreTracks()
	local idle1Id = resolveAnimId(self.cfg, "Idle1")
	local idle2Id = resolveAnimId(self.cfg, "Idle2")
	local runId = resolveAnimId(self.cfg, "Run")
	local flightId = resolveAnimId(self.cfg, "FlightLoop")

	self:_loadTrack("Idle1", idle1Id, Enum.AnimationPriority.Idle, true)
	self:_loadTrack("Idle2", idle2Id, Enum.AnimationPriority.Idle, false)
	self:_loadTrack("Run", runId, Enum.AnimationPriority.Movement, true)
	self:_loadTrack("FlightLoop", flightId, Enum.AnimationPriority.Movement, true)

	if self.tracks.Idle1 then
		self:_selectTrack("Idle1", 0.05)
	elseif self.tracks.Idle2 then
		-- Fallback seguro si faltase Idle1
		self.tracks.Idle2.Looped = true
		self:_selectTrack("Idle2", 0.05)
	end
end

local function isIdleTrackName(name)
	return name == "Idle1" or name == "Idle2"
end

local function fadeDuration(fromTrack, toTrack)
	if fromTrack == "FlightLoop" and toTrack == "Run" then
		return 0.28
	elseif fromTrack == "FlightLoop" and isIdleTrackName(toTrack) then
		return 0.34
	elseif isIdleTrackName(fromTrack) and toTrack == "FlightLoop" then
		return 0.22
	elseif isIdleTrackName(fromTrack) and isIdleTrackName(toTrack) then
		return 0.50
	end
	return 0.22
end

function DragonAnimations:_selectTrack(targetName, forcedFade, restartFromZero)
	if targetName == self.currentName and not restartFromZero then return end
	local incoming = self.tracks[targetName]
	if not incoming then return end

	local fade = forcedFade or fadeDuration(self.currentName, targetName)
	if self.currentName and self.currentName ~= targetName and self.tracks[self.currentName] then
		self.tracks[self.currentName]:AdjustWeight(0, fade)
	end
	if restartFromZero then
		incoming:Stop(0)
		incoming.TimePosition = 0
		incoming:Play(fade, 1, 1)
	elseif not incoming.IsPlaying then
		incoming.TimePosition = 0
		incoming:Play(fade, 1, 1)
	else
		incoming:AdjustWeight(1, fade)
	end
	self.currentName = targetName
	if self.dtRoot and self.dtRoot.Parent then
		self.dtRoot:SetAttribute(DragonAttributes.ClientAnimation, targetName)
	end
end

function DragonAnimations:_resetAmbientTimer(reroll)
	self.idlePhase = "IDLE1"
	self.idleTimer = 0.0
	self.preTimer = 0.0
	if reroll then
		self.ambientFraction = self.rng:NextNumber()
	end
end

function DragonAnimations:_updateIdleState(dt, isMounted)
	local cfg = self.cfg
	local hasBothIdles = (self.tracks.Idle1 ~= nil and self.tracks.Idle2 ~= nil)
	if not hasBothIdles then
		local fallback = self.tracks.Idle1 and "Idle1" or "Idle2"
		self.idlePhase = "IDLE1"
		self:_selectTrack(fallback)
		return
	end

	local allowAmbient = (cfg.AmbientIdleEnabled == true) and ((not isMounted) or (cfg.AmbientIdleMountedEnabled == true))
	if not allowAmbient then
		if self.idlePhase ~= "IDLE1" or self.currentName ~= "Idle1" then
			self:_resetAmbientTimer(false)
			self:_selectTrack("Idle1", cfg.AmbientIdleExitFadeSec or 0.55)
		end
		return
	end

	if self.idlePhase == "IDLE1" then
		self:_selectTrack("Idle1")
		self.idleTimer += dt

		local ovMin = self.dtRoot and tonumber(self.dtRoot:GetAttribute("Wyvern_AmbientMinIntervalSec"))
		local ovMax = self.dtRoot and tonumber(self.dtRoot:GetAttribute("Wyvern_AmbientMaxIntervalSec"))
		local minWait = math.max(0.5, ovMin or cfg.AmbientIdleMinIntervalSec or 30.0)
		local maxWait = math.max(minWait, ovMax or cfg.AmbientIdleMaxIntervalSec or 60.0)
		local mult = isMounted and math.max(1.0, cfg.AmbientIdleMountedIntervalMultiplier or 1.6) or 1.0
		local targetWait = (minWait + (maxWait - minWait) * self.ambientFraction) * mult

		if self.idleTimer >= targetWait then
			self.idlePhase = "IDLE2_PRE"
			self.preTimer = 0.0
		end
	elseif self.idlePhase == "IDLE2_PRE" then
		self:_selectTrack("Idle1")
		self.preTimer += dt
		local preDur = math.max(0.05, cfg.AmbientIdlePreFadeSec or 0.45)
		if self.preTimer >= preDur then
			self.idlePhase = "IDLE2_PLAYING"
			self.idle2StartClock = os.clock()
			self.tracks.Idle2.Looped = false
			self:_selectTrack("Idle2", cfg.AmbientIdleEnterFadeSec or 0.50, true)
		end
	elseif self.idlePhase == "IDLE2_PLAYING" then
		local idle2Track = self.tracks.Idle2
		local exitFade = math.max(0.15, cfg.AmbientIdleExitFadeSec or 0.55)
		local elapsed = os.clock() - self.idle2StartClock
		local nearEnd = (idle2Track.Length > 0.8) and (idle2Track.TimePosition >= idle2Track.Length - exitFade * 0.65)
		local timedOut = (elapsed >= math.max(idle2Track.Length, 4.2) + 0.25)
		if elapsed > 0.30 and ((not idle2Track.IsPlaying) or nearEnd or timedOut) then
			self:_resetAmbientTimer(true)
			self:_selectTrack("Idle1", exitFade)
		end
	end
end

function DragonAnimations:Update(dt, motionState, horizSpeed, airSpeed, isBoosting, isLocalRider, isMounted)
	dt = math.clamp(dt or (1 / 60), 0.001, 0.1)

	local wantsMove = (motionState ~= "GROUNDED_IDLE") or ((horizSpeed or 0) > 1.2)
	if not wantsMove then
		self:_updateIdleState(dt, isMounted == true)
	else
		local wasInAmbientOrPre = (self.idlePhase ~= "IDLE1") or (self.currentName == "Idle2")
		self:_resetAmbientTimer(wasInAmbientOrPre)
		local wanted = STATE_TO_TRACK[motionState]
		if not wanted or wanted == "Idle1" then
			wanted = ((horizSpeed or 0) > 1.2) and "Run" or "FlightLoop"
		end
		local forcedFade = wasInAmbientOrPre and (self.cfg.AmbientIdleInterruptFadeSec or 0.22) or nil
		self:_selectTrack(wanted, forcedFade)
	end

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

function DragonAnimations:GetIKMixInfo()
	local cfg = self.cfg
	local headSuppress = cfg.HeadIKWeightIdle2SuppressionFactor or 0.10
	local tailSuppress = cfg.TailIdle2SuppressionFactor or 0.20

	local headIKScale = 1.0
	local tailScale = 1.0
	if self.idlePhase == "IDLE2_PRE" then
		local preDur = math.max(0.05, cfg.AmbientIdlePreFadeSec or 0.45)
		local t = math.clamp(self.preTimer / preDur, 0, 1)
		headIKScale = 1.0 - t * (1.0 - headSuppress)
		tailScale = 1.0 - t * (1.0 - tailSuppress)
	elseif self.idlePhase == "IDLE2_PLAYING" or self.currentName == "Idle2" then
		headIKScale = headSuppress
		tailScale = tailSuppress
	end

	return {
		animName = self.currentName or "Idle1",
		idlePhase = self.idlePhase,
		headIKScale = headIKScale,
		tailScale = tailScale,
	}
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
