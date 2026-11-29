-- DragonDynamics.lua
-- V042: Orquesta rotacion visual, animaciones locales, montura dinamica 6-DOF e IK (cabeza LookAt + cola procedural).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local wyvV040 = ReplicatedStorage:WaitForChild("WyvernV040")
local DragonAttributes = require(wyvV040.Shared.DragonAttributes)
local GroundSensor = require(wyvV040.Shared.GroundSensor)

local DragonRotation = require(script.Parent.DragonRotation)
local DragonAnimations = require(script.Parent.DragonAnimations)
local DragonMountSync = require(script.Parent.DragonMountSync)
local DragonIK = require(script.Parent.DragonIK)

local DragonDynamics = {}
DragonDynamics.__index = DragonDynamics

function DragonDynamics.new(config, wyvern, hrp, dtRoot, dragonRig)
	local self = setmetatable({}, DragonDynamics)
	self.cfg = config
	self.wyvern = wyvern
	self.hrp = hrp
	self.dtRoot = dtRoot
	self.rig = dragonRig
	self.rigRoot = dragonRig.PrimaryPart or dragonRig:FindFirstChild("RootPart")
	assert(self.rigRoot, "[DragonDynamics V040] DragonRig sin RootPart")

	self.excludeParams = GroundSensor.BuildExcludeParams({ wyvern, dragonRig })
	self.rotation = DragonRotation.new(config, wyvern, hrp, self.rigRoot, self.excludeParams)
	self.animations = DragonAnimations.new(config, dragonRig, dtRoot)
	self.mountSync = DragonMountSync.new(config, hrp, self.rigRoot)
	self.ik = DragonIK.new(config, dragonRig, hrp, self.rigRoot, dtRoot)

	self.cachedRiderChar = nil
	self.lastMotionState = "GROUNDED_IDLE"
	self.visible = true
	return self
end

function DragonDynamics:_refreshRayExclusions()
	local uid = self.dtRoot:GetAttribute(DragonAttributes.RiderUserId) or 0
	local char = nil
	if uid > 0 then
		local p = Players:GetPlayerByUserId(uid)
		char = p and p.Character or nil
	end
	if char ~= self.cachedRiderChar then
		self.cachedRiderChar = char
		local list = { self.wyvern, self.rig }
		if char and char.Parent then
			table.insert(list, char)
		end
		self.rotation:SetExcludeList(list)
	end
end

function DragonDynamics:SetVisible(isVisible)
	self.visible = isVisible
	if isVisible then
		if self.rig.Parent ~= self.wyvern then
			self.rig.Parent = self.wyvern
		end
	else
		if self.rig.Parent ~= ReplicatedStorage then
			self.rig.Parent = ReplicatedStorage
		end
	end
end

function DragonDynamics:_readEffectiveState()
	local dtRoot = self.dtRoot
	local uid = dtRoot:GetAttribute(DragonAttributes.RiderUserId) or 0
	local mountState = tostring(dtRoot:GetAttribute(DragonAttributes.MountState) or "UNMOUNTED")
	local isMountActive = (mountState == "MOUNTED")
	local isLocalRider = isMountActive and (uid == Players.LocalPlayer.UserId)
	local authMode = dtRoot:GetAttribute(DragonAttributes.PhysicsAuthorityMode) or self.cfg.PhysicsAuthorityMode
	local useLocalClientAttrs = (authMode == "ClientDelegated" and isLocalRider)

	local motionState, airSpeed, groundSpeed, yawRate, pitchDeg, isBoosting, isHovering
	if useLocalClientAttrs then
		motionState = tostring(dtRoot:GetAttribute(DragonAttributes.MotionState) or "GROUNDED_IDLE")
		airSpeed = tonumber(dtRoot:GetAttribute(DragonAttributes.FlightSpeed)) or 0
		groundSpeed = tonumber(dtRoot:GetAttribute(DragonAttributes.GroundSpeed)) or 0
		yawRate = tonumber(dtRoot:GetAttribute(DragonAttributes.FlightHeadingDeltaPerSecond)) or 0
		pitchDeg = tonumber(dtRoot:GetAttribute(DragonAttributes.FlightPitch)) or 0
		isBoosting = dtRoot:GetAttribute(DragonAttributes.FlightIsBoosting) == true
		isHovering = dtRoot:GetAttribute(DragonAttributes.IsHovering) == true
	else
		motionState = tostring(dtRoot:GetAttribute("Rep_MotionState") or dtRoot:GetAttribute(DragonAttributes.MotionState) or "GROUNDED_IDLE")
		airSpeed = tonumber(dtRoot:GetAttribute("Rep_FlightSpeed") or dtRoot:GetAttribute(DragonAttributes.FlightSpeed)) or 0
		groundSpeed = tonumber(dtRoot:GetAttribute("Rep_GroundSpeed") or dtRoot:GetAttribute(DragonAttributes.GroundSpeed)) or 0
		yawRate = tonumber(dtRoot:GetAttribute("Rep_HeadingDelta") or dtRoot:GetAttribute(DragonAttributes.FlightHeadingDeltaPerSecond)) or 0
		pitchDeg = tonumber(dtRoot:GetAttribute("Rep_FlightPitch") or dtRoot:GetAttribute(DragonAttributes.FlightPitch)) or 0
		isBoosting = (dtRoot:GetAttribute("Rep_IsBoosting") == true) or (dtRoot:GetAttribute(DragonAttributes.FlightIsBoosting) == true)
		isHovering = (motionState == "FLIGHT" and airSpeed <= 3.0)
	end

	return {
		mountState = mountState,
		isLocalRider = isLocalRider,
		uid = uid,
		isClientDelegatedOwner = useLocalClientAttrs,
		motionState = motionState,
		airSpeed = airSpeed,
		groundSpeed = groundSpeed,
		yawRate = yawRate,
		pitchDeg = pitchDeg,
		isBoosting = isBoosting,
		isHovering = isHovering,
	}
end

function DragonDynamics:StepPreSimulation(dt)
	if not self.visible or not self.dtRoot.Parent then return end
	local procEnabled = self.dtRoot:GetAttribute(DragonAttributes.ProceduralMotionEnabled) ~= false
	if procEnabled then
		self.ik:StepPreSimulation(dt)
	else
		self.ik:RestoreTail()
	end
end

function DragonDynamics:StepRender(dt)
	if not self.visible or not self.hrp.Parent or not self.dtRoot.Parent then return end

	self:_refreshRayExclusions()
	local st = self:_readEffectiveState()
	self.lastMotionState = st.motionState

	local isGrounded = (st.motionState == "GROUNDED_IDLE" or st.motionState == "GROUNDED_RUN" or st.motionState == "GROUND_RECOVERY")
	self.rotation:StepRender(dt, isGrounded, st.isLocalRider, st.yawRate)

	local vel = self.hrp.AssemblyLinearVelocity
	local realHoriz = Vector3.new(vel.X, 0, vel.Z).Magnitude
	local isMounted = (st.uid ~= nil and st.uid > 0)
	self.animations:Update(dt, st.motionState, math.max(realHoriz, st.groundSpeed), math.max(vel.Magnitude, st.airSpeed), st.isBoosting, st.isLocalRider, isMounted)
	st.animInfo = self.animations:GetIKMixInfo()

	local procEnabled = self.dtRoot:GetAttribute(DragonAttributes.ProceduralMotionEnabled) ~= false
	if procEnabled then
		self.ik:StepRender(dt, st, self.rigRoot.CFrame)
	elseif self.ik.headIK then
		self.ik.headIK.Enabled = false
		self.ik.headIK.Weight = 0
	end

	-- Sincronizacion de montura tras rotacion, animaciones y actualizacion de objetivo IK
	self.mountSync:UpdateVisual(st.uid, st.isClientDelegatedOwner, st.mountState)
end

function DragonDynamics:Destroy()
	self.ik:Destroy()
	self.mountSync:Destroy()
	self.animations:Destroy()
	if self.rig then
		self.rig:Destroy()
	end
end

return DragonDynamics
