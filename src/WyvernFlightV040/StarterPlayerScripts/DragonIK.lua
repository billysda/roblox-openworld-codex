-- DragonIK.lua
-- V042: IKControl LookAt (Cuello_2_026 -> Cabeza_028) inspirado en HTTYD + cola procedural (Cola_1..7 en PreSimulation).
-- No controla Cuello_1_025 (reservado al Animator y Mount1_1) ni modifica la camara.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local wyvV040 = ReplicatedStorage:WaitForChild("WyvernV040")
local CFrameSpring = require(wyvV040.Shared.CFrameSpring)
local Spring = require(wyvV040.Shared.Spring)

local DragonIK = {}
DragonIK.__index = DragonIK

local TAIL_NAMES = {
	"Cola_1_076",
	"Cola_2_077",
	"Cola_3_078",
	"Cola_4_079",
	"Cola_5_080",
	"Cola_6_081",
	"Cola_7_082",
}

local function isFiniteVec3(v)
	return typeof(v) == "Vector3" and v.X == v.X and v.Y == v.Y and v.Z == v.Z and v.Magnitude < 1e6
end

local function mirrorAcrossForward(vec, forwardUnit)
	return vec - 2 * vec:Dot(forwardUnit) * forwardUnit
end

local function findNearestPlayerTarget(originPos, maxRange, forwardUnit)
	local bestPos = nil
	local bestDist = maxRange
	for _, plr in ipairs(Players:GetPlayers()) do
		local ch = plr.Character
		local hum = ch and ch:FindFirstChildOfClass("Humanoid")
		local root = ch and ch:FindFirstChild("HumanoidRootPart")
		local head = ch and ch:FindFirstChild("Head")
		if ch and hum and hum.Health > 0 and root then
			local targetPos = head and head.Position or (root.Position + Vector3.new(0, 1.5, 0))
			local delta = targetPos - originPos
			local dist = delta.Magnitude
			if dist > 0.5 and dist < bestDist then
				if forwardUnit:Dot(delta.Unit) > -0.25 then
					bestDist = dist
					bestPos = targetPos
				end
			end
		end
	end
	return bestPos
end

function DragonIK.new(config, rigModel, hrp, rigRoot, dtRoot)
	local self = setmetatable({}, DragonIK)
	self.cfg = config
	self.rig = rigModel
	self.hrp = hrp
	self.rigRoot = rigRoot
	self.dtRoot = dtRoot

	self.headIK = nil
	self.lookTarget = nil
	self.chainRoot = nil
	self.endEffector = nil
	self.headSpring = CFrameSpring.new(CFrame.identity, config.HeadIKSpringSpeed or 5.5, config.HeadIKSpringDamper or 0.92)
	self.headWeight = 0.0

	self.tailRecords = {}
	self.tailBlendSpring = Spring.new(0.0) -- 1 = tierra, 0 = vuelo
	self.tailBlendSpring.Speed = 5.0
	self.tailBlendSpring.Damper = 1.0
	self.tailGroundYawSpring = Spring.new(0.0)
	self.tailGroundPitchSpring = Spring.new(0.0)
	self.tailAirYawSpring = Spring.new(0.0)
	self.tailAirPitchSpring = Spring.new(0.0)
	for _, sp in ipairs({ self.tailGroundYawSpring, self.tailGroundPitchSpring, self.tailAirYawSpring, self.tailAirPitchSpring }) do
		sp.Speed = config.TailSpringSpeed or 8.0
		sp.Damper = config.TailSpringDamper or 0.95
	end
	self.lastRigRot = rigRoot and rigRoot.CFrame.Rotation or CFrame.identity
	self.lastRigFwd = rigRoot and rigRoot.CFrame.LookVector or Vector3.new(0, 0, -1)
	self.tailActive = false

	self:_setupHeadIK()
	self:_setupTailBones()
	return self
end

function DragonIK:_setupHeadIK()
	if not self.rig or not self.rigRoot then return end
	local oldIK = self.rig:FindFirstChild("WyvernHeadLookIK")
	if oldIK then oldIK:Destroy() end
	local oldTarget = self.rig:FindFirstChild("WyvernHeadLookTarget")
	if oldTarget then oldTarget:Destroy() end

	local chainRoot = self.rigRoot:FindFirstChild(self.cfg.HeadIKChainRoot or "Cuello_2_026", true)
	local endEff = self.rigRoot:FindFirstChild(self.cfg.HeadIKEndEffector or "Cabeza_028", true)
	if not (chainRoot and chainRoot:IsA("Bone") and endEff and endEff:IsA("Bone")) then
		warn("[DragonIK V042] No se encontraron huesos para HeadLook IKControl")
		return
	end

	self.chainRoot = chainRoot
	self.endEffector = endEff

	local targetPart = Instance.new("Part")
	targetPart.Name = "WyvernHeadLookTarget"
	targetPart.Size = Vector3.new(1, 1, 1)
	targetPart.Transparency = 1
	targetPart.Anchored = true
	targetPart.CanCollide = false
	targetPart.CanQuery = false
	targetPart.CanTouch = false
	targetPart.Massless = true
	targetPart.CastShadow = false
	targetPart.CFrame = self.rigRoot.CFrame * CFrame.new(0, 4, -self.cfg.HeadIKLookDistance)
	targetPart.Parent = self.rig

	local ik = Instance.new("IKControl")
	ik.Name = "WyvernHeadLookIK"
	ik.Type = Enum.IKControlType.LookAt
	ik.ChainRoot = chainRoot
	ik.EndEffector = endEff
	ik.Target = targetPart
	ik.SmoothTime = 0
	ik.Priority = 0
	ik.Weight = 0
	ik.Enabled = true
	local offDeg = self.cfg.HeadIKEndEffectorOffsetDeg or Vector3.new(112, 0, 0)
	ik.EndEffectorOffset = CFrame.Angles(math.rad(offDeg.X), math.rad(offDeg.Y), math.rad(offDeg.Z))
	ik.Parent = self.rig

	self.lookTarget = targetPart
	self.headIK = ik
end

function DragonIK:_setupTailBones()
	table.clear(self.tailRecords)
	if not self.rigRoot then return end
	local names = (self.cfg and self.cfg.TailBoneNames) or TAIL_NAMES
	for _, nm in ipairs(names) do
		local b = self.rigRoot:FindFirstChild(nm, true)
		if b and b:IsA("Bone") then
			table.insert(self.tailRecords, {
				bone = b,
				lastOffset = CFrame.identity,
				lastWritten = nil,
			})
		end
	end
end

function DragonIK:RestoreTail()
	for _, rec in ipairs(self.tailRecords) do
		if rec.bone and rec.bone.Parent and rec.lastWritten and rec.bone.Transform == rec.lastWritten then
			rec.bone.Transform = rec.bone.Transform * rec.lastOffset:Inverse()
		end
		rec.lastOffset = CFrame.identity
		rec.lastWritten = nil
	end
	self.tailActive = false
end

function DragonIK:_computeClampedRelLook(rigCF, worldDir, allowPitch)
	if not isFiniteVec3(worldDir) or worldDir.Magnitude < 1e-4 then
		return CFrame.identity
	end
	local relDir = rigCF.Rotation:VectorToObjectSpace(worldDir.Unit)
	if not isFiniteVec3(relDir) or relDir.Magnitude < 1e-4 then
		return CFrame.identity
	end
	local localCF = CFrame.lookAt(Vector3.zero, relDir.Unit, Vector3.yAxis)
	local pitchRad, yawRad = localCF:ToOrientation()

	local maxYaw = math.rad(self.cfg.HeadIKMaxYawDeg or 68.0)
	local maxUp = math.rad(self.cfg.HeadIKMaxPitchUpDeg or 35.0)
	local maxDown = math.rad(self.cfg.HeadIKMaxPitchDownDeg or 42.0)

	yawRad = math.clamp(yawRad, -maxYaw, maxYaw)
	pitchRad = allowPitch and math.clamp(pitchRad, -maxDown, maxUp) or 0.0
	return CFrame.fromEulerAnglesYXZ(pitchRad, yawRad, 0)
end

function DragonIK:_computeDesiredHeadGoal(st, rigCF)
	local cfg = self.cfg
	local headEnabled = (cfg.HeadIKEnabled == true) and (not self.dtRoot or self.dtRoot:GetAttribute("Wyvern_HeadIKEnabled") ~= false)
	if not headEnabled or not self.headIK or not self.lookTarget then
		return CFrame.identity, 0.0
	end

	-- Sincronizar EndEffectorOffset si se ajusta en caliente en Config
	local offDeg = cfg.HeadIKEndEffectorOffsetDeg or Vector3.new(112, 0, 0)
	self.headIK.EndEffectorOffset = CFrame.Angles(math.rad(offDeg.X), math.rad(offDeg.Y), math.rad(offDeg.Z))

	local rigFwd = rigCF.LookVector
	local dist = cfg.HeadIKLookDistance or 30.0
	local isMounted = (st.uid and st.uid > 0)
	local ms = st.motionState or "GROUNDED_IDLE"
	local isAir = (ms == "FLIGHT" or ms == "TAKEOFF")
	local animInfo = st.animInfo or { animName = "Idle1", idlePhase = "IDLE1", headIKScale = 1.0, tailScale = 1.0 }
	local headIKScale = math.clamp(animInfo.headIKScale or 1.0, 0.0, 1.0)
	local allowGroundPitch = (ms == "GROUNDED_IDLE") and (animInfo.animName == "Idle1") and (animInfo.idlePhase == "IDLE1")

	if not isMounted then
		local effPos = self.endEffector and self.endEffector.TransformedWorldCFrame.Position or rigCF.Position
		local playerTarget = nil
		local observeUid = self.dtRoot and tonumber(self.dtRoot:GetAttribute("Wyvern_ObserveTargetUserId")) or 0
		if observeUid and observeUid > 0 then
			local targetPlr = Players:GetPlayerByUserId(observeUid)
			local ch = targetPlr and targetPlr.Character
			local hum = ch and ch:FindFirstChildOfClass("Humanoid")
			local head = ch and (ch:FindFirstChild("Head") or ch:FindFirstChild("HumanoidRootPart"))
			if ch and hum and hum.Health > 0 and head and (head.Position - effPos).Magnitude <= (cfg.HeadIKUnmountedRange or 45.0) + 12.0 then
				playerTarget = head.Position
			end
		end
		if not playerTarget then
			playerTarget = findNearestPlayerTarget(effPos, cfg.HeadIKUnmountedRange or 45.0, rigFwd)
		end
		if not playerTarget then
			return CFrame.identity, 0.0
		end
		local dir = (playerTarget - effPos)
		if rigFwd:Dot(dir.Unit) < 0 then
			dir = mirrorAcrossForward(dir, rigFwd)
		end
		local baseUnmountedW = (ms == "GROUNDED_IDLE")
			and ((cfg.HeadIKWeightIdle1Unmounted or 0.62) * headIKScale)
			or (cfg.HeadIKWeightUnmounted or 0.32)
		return self:_computeClampedRelLook(rigCF, dir, true), baseUnmountedW
	end

	-- Base de peso segun estado de locomocion y animacion activa
	local targetWeight
	if not isAir then
		if ms == "GROUNDED_RUN" or ms == "GROUND_RECOVERY" then
			targetWeight = cfg.HeadIKWeightRun or 0.48
		else
			targetWeight = (cfg.HeadIKWeightIdle1Mounted or 0.56) * headIKScale
		end
	else
		targetWeight = st.isHovering and (cfg.HeadIKWeightHover or 0.65) or (cfg.HeadIKWeightFlight or 0.72)
		local pitchDeg = st.pitchDeg or 0
		if pitchDeg < -25.0 then
			local diveT = math.clamp((-pitchDeg - 25.0) / 35.0, 0, 1)
			local diveW = cfg.HeadIKWeightDiving or 0.28
			targetWeight = targetWeight + (diveW - targetWeight) * diveT
		end
		if st.isBoosting then
			targetWeight = math.min(targetWeight, cfg.HeadIKWeightBoost or 0.35)
		end
	end

	-- Solo el jinete local orienta la cabeza hacia su camara; observadores miran rumbo de vuelo
	local lookDir = rigFwd
	local allowPitch = isAir or allowGroundPitch
	if st.isLocalRider then
		local cam = Workspace.CurrentCamera
		if cam then
			local camLook = cam.CFrame.LookVector
			local backAngleLimit = math.rad(cfg.HeadIKCameraBackAngleDeg or 42.0)
			local dotMetric = rigFwd:Dot(camLook.Unit) * (math.pi * 0.5)
			if dotMetric < -backAngleLimit then
				-- Camara mirando hacia atras: proyectar al frente suave y amortiguar peso
				local aheadPt = (cam.CFrame * CFrame.new(0, 0, 100)).Position
				local headPos = self.endEffector and self.endEffector.TransformedWorldCFrame.Position or rigCF.Position
				lookDir = (aheadPt - headPos)
				allowPitch = true
				targetWeight *= 0.45
			else
				lookDir = camLook
			end
			if rigFwd:Dot(lookDir.Unit) < 0 then
				lookDir = mirrorAcrossForward(lookDir, rigFwd)
			end
		end
	elseif self.hrp and self.hrp.Parent and isAir then
		local vel = self.hrp.AssemblyLinearVelocity
		if vel.Magnitude > 8.0 then
			lookDir = vel.Unit
			allowPitch = true
		end
	end

	return self:_computeClampedRelLook(rigCF, lookDir * dist, allowPitch), targetWeight
end

function DragonIK:StepRender(dt, st, rigCF)
	dt = math.clamp(dt, 0.001, 0.1)
	local cfg = self.cfg

	-- 1. HeadLook IKControl (lectura unicamente; no escribe Camera ni HumanoidRootPart)
	if self.headIK and self.lookTarget then
		local goalRelRot, targetWeight = self:_computeDesiredHeadGoal(st, rigCF)
		self.headSpring.Speed = cfg.HeadIKSpringSpeed or 5.5
		self.headSpring.Damper = cfg.HeadIKSpringDamper or 0.92
		self.headSpring.Target = goalRelRot
		local smoothedRel = self.headSpring:Step(dt)

		local alphaW = 1.0 - math.exp(-(cfg.HeadIKWeightSmoothSpeed or 6.0) * dt)
		self.headWeight += (targetWeight - self.headWeight) * alphaW
		if targetWeight <= 0.001 and self.headWeight < 0.005 then
			self.headWeight = 0.0
		end

		local clampedW = math.clamp(self.headWeight, 0.0, 1.0)
		local headEnabled = (cfg.HeadIKEnabled == true) and (not self.dtRoot or self.dtRoot:GetAttribute("Wyvern_HeadIKEnabled") ~= false)
		self.headIK.Enabled = headEnabled and (clampedW > 0.001)
		self.headIK.Weight = clampedW

		local dist = cfg.HeadIKLookDistance or 30.0
		local anchorPos = (self.endEffector and self.endEffector.Parent)
			and self.endEffector.TransformedWorldCFrame.Position
			or rigCF.Position
		local targetRot = rigCF.Rotation * smoothedRel
		self.lookTarget.CFrame = CFrame.new(anchorPos) * targetRot * CFrame.new(0, 0, -dist)
	end

	-- 2. Calculo de resortes para cola procedural (aplicado luego en PreSimulation)
	if not cfg.TailProceduralEnabled then
		self.lastRigRot = rigCF.Rotation
		self.lastRigFwd = rigCF.LookVector
		return
	end

	local ms = st.motionState or "GROUNDED_IDLE"
	local isAir = (ms == "FLIGHT" or ms == "TAKEOFF")
	self.tailBlendSpring.Target = isAir and 0.0 or 1.0
	self.tailBlendSpring:Step(dt)

	local curRot = rigCF.Rotation
	local deltaRot = curRot:ToObjectSpace(self.lastRigRot)
	self.lastRigRot = curRot
	local dPitch = deltaRot:ToOrientation()

	-- Heading XZ horizontal sin acoplamiento Euler bajo roll de alabeo
	local curFwdXZ = Vector3.new(rigCF.LookVector.X, 0, rigCF.LookVector.Z)
	local prevFwdXZ = Vector3.new(self.lastRigFwd.X, 0, self.lastRigFwd.Z)
	local dHeading = 0.0
	if curFwdXZ.Magnitude > 1e-3 and prevFwdXZ.Magnitude > 1e-3 then
		local cfU = curFwdXZ.Unit
		local pfU = prevFwdXZ.Unit
		dHeading = math.atan2(pfU:Cross(cfU).Y, math.clamp(pfU:Dot(cfU), -1, 1))
	end
	self.lastRigFwd = rigCF.LookVector

	local maxGroundYaw = math.rad(cfg.TailGroundYawMaxDeg or 18.0)
	local maxGroundPitch = math.rad(cfg.TailGroundPitchMaxDeg or 6.0)

	if not isAir then
		local tailMix = st.animInfo and st.animInfo.tailScale or 1.0
		local idleTailScale = (ms == "GROUNDED_IDLE") and ((cfg.TailIdleMotionScale or 0.65) * tailMix) or 1.0
		-- Giro a la derecha -> dHeading < 0 -> yawZ < 0 curva la punta hacia +X (derecha)
		self.tailGroundYawSpring.Target = math.clamp((dHeading / dt) * 0.16 * idleTailScale, -maxGroundYaw, maxGroundYaw)
		self.tailGroundPitchSpring.Target = math.clamp(-(dPitch / dt) * 0.10 * idleTailScale, -maxGroundPitch, maxGroundPitch)
		self.tailAirYawSpring.Target = 0.0
		self.tailAirPitchSpring.Target = 0.0
	else
		local vel = (self.hrp and self.hrp.Parent) and self.hrp.AssemblyLinearVelocity or Vector3.zero
		local speed = vel.Magnitude
		local minSpd = cfg.TailHoverMinSpeed or 12.0
		local maxAirYaw = math.rad(cfg.TailAirYawMaxDeg or 26.0)
		local maxAirPitch = math.rad(cfg.TailAirPitchMaxDeg or 14.0)

		if speed <= minSpd then
			-- En Hover, disminuir influencia gradualmente hasta la pose animada original
			self.tailAirYawSpring.Target = 0.0
			self.tailAirPitchSpring.Target = 0.0
		else
			local speedAtten = math.clamp((speed - minSpd) / math.max((cfg.CruiseSpeed or 80) - minSpd, 10), 0, 1)
			local relVelY = curRot:VectorToObjectSpace(vel.Unit).Y
			self.tailAirYawSpring.Target = math.clamp((dHeading / dt) * 0.36 * speedAtten, -maxAirYaw, maxAirYaw)
			self.tailAirPitchSpring.Target = math.clamp(-relVelY * 0.85 * speedAtten, -maxAirPitch, maxAirPitch)
		end
		self.tailGroundYawSpring.Target = 0.0
		self.tailGroundPitchSpring.Target = 0.0
	end

	for _, sp in ipairs({ self.tailGroundYawSpring, self.tailGroundPitchSpring, self.tailAirYawSpring, self.tailAirPitchSpring }) do
		sp.Speed = cfg.TailSpringSpeed or 8.0
		sp.Damper = cfg.TailSpringDamper or 0.95
		sp:Step(dt)
	end
end

function DragonIK:StepPreSimulation(_dt)
	if not self.cfg.TailProceduralEnabled or #self.tailRecords == 0 then
		if self.tailActive then
			self:RestoreTail()
		end
		return
	end

	local gW = math.clamp(self.tailBlendSpring.Position, 0, 1)
	local yawZ = self.tailGroundYawSpring.Position * gW + self.tailAirYawSpring.Position * (1.0 - gW)
	local pitchX = self.tailGroundPitchSpring.Position * gW + self.tailAirPitchSpring.Position * (1.0 - gW)
	if math.abs(yawZ) < 1e-4 and math.abs(pitchX) < 1e-4 then
		if self.tailActive then
			self:RestoreTail()
		end
		return
	end
	self.tailActive = true

	local count = #self.tailRecords
	local sumW = 0.0
	for i = 1, count do
		sumW += (i / count)
	end
	local norm = (sumW > 0) and (1.0 / sumW) or 1.0

	for i, rec in ipairs(self.tailRecords) do
		local bone = rec.bone
		if bone and bone.Parent then
			local w = (i / count) * norm
			-- En huesos Cola_1..7: +X = derecha (Pitch), -Z = dorsal arriba (YawZ < 0 gira punta a +X)
			local offset = CFrame.Angles(pitchX * w, 0, yawZ * w)
			local base = bone.Transform
			if rec.lastWritten and base == rec.lastWritten then
				base *= rec.lastOffset:Inverse()
			end
			bone.Transform = base * offset
			rec.lastOffset = offset
			rec.lastWritten = bone.Transform
		end
	end
end

function DragonIK:Destroy()
	self:RestoreTail()
	if self.headIK then
		self.headIK:Destroy()
		self.headIK = nil
	end
	if self.lookTarget then
		self.lookTarget:Destroy()
		self.lookTarget = nil
	end
	table.clear(self.tailRecords)
	self.chainRoot = nil
	self.endEffector = nil
end

return DragonIK
