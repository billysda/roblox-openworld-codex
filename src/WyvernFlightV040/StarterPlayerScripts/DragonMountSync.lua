-- DragonMountSync.lua
-- V042: Sincronizacion dinamica 6-DOF del jinete sobre Mount1_1 (Cuello_1_025) + animacion WyvernPlayerMounted.
-- Reemplaza el desplazamiento vertical truncado (deltaY * 0.55) siguiendo exactamente el patron HTTYD.

local KeyframeSequenceProvider = game:GetService("KeyframeSequenceProvider")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local wyvV040 = ReplicatedStorage:WaitForChild("WyvernV040")

local DragonMountSync = {}
DragonMountSync.__index = DragonMountSync

local cachedRegisteredAnimIds = {}

local function isFiniteNumber(x)
	return type(x) == "number" and x == x and x > -1e8 and x < 1e8
end

local function isFiniteCFrame(cf)
	if typeof(cf) ~= "CFrame" then return false end
	local p = cf.Position
	local look = cf.LookVector
	return isFiniteNumber(p.X) and isFiniteNumber(p.Y) and isFiniteNumber(p.Z)
		and isFiniteNumber(look.X) and isFiniteNumber(look.Y) and isFiniteNumber(look.Z)
end

local function resolveMountedAnimId(cfg)
	if type(cfg.RiderMountedAnimationId) == "string" and cfg.RiderMountedAnimationId ~= "" then
		return cfg.RiderMountedAnimationId
	end
	local assets = wyvV040:FindFirstChild("Assets")
	local kfsName = cfg.RiderMountedAnimationAssetName or "WyvernPlayerMounted"
	local kfs = assets and (assets:FindFirstChild(kfsName) or assets:FindFirstChild(kfsName, true))
	if kfs and kfs:IsA("KeyframeSequence") then
		if cachedRegisteredAnimIds[kfs] then
			return cachedRegisteredAnimIds[kfs]
		end
		local ok, hashId = pcall(function()
			return KeyframeSequenceProvider:RegisterKeyframeSequence(kfs)
		end)
		if ok and type(hashId) == "string" and hashId ~= "" then
			cachedRegisteredAnimIds[kfs] = hashId
			return hashId
		end
	end
	return nil
end

function DragonMountSync.new(config, hrp, rigRoot)
	local self = setmetatable({}, DragonMountSync)
	self.cfg = config
	self.hrp = hrp
	self.rigRoot = rigRoot

	local parentBone = rigRoot and (
		rigRoot:FindFirstChild(config.MountParentBoneName or "Cuello_1_025", true)
		or rigRoot:FindFirstChild(config.MountFallbackBoneName or "Pecho_3_024", true)
	)
	self.mountBone = (parentBone and parentBone:IsA("Bone")) and parentBone or nil
	self.mountBoneAtt = nil

	if self.mountBone then
		local attName = config.MountAttachmentName or "Mount1_1"
		local existing = self.mountBone:FindFirstChild(attName)
		if existing and existing:IsA("Attachment") then
			self.mountBoneAtt = existing
		else
			local att = Instance.new("Attachment")
			att.Name = attName
			att.Parent = self.mountBone
			self.mountBoneAtt = att
		end
		self:_applyMountAttachmentCalibration()
	else
		warn("[DragonMountSync V042] No se encontro hueso anatómico de montura en WyvernVisualRig")
	end

	self.riderAnimUserId = 0
	self.riderAnimator = nil
	self.riderAnimInst = nil
	self.riderTrack = nil
	self.reparentedAtt = nil
	return self
end

function DragonMountSync:_applyMountAttachmentCalibration()
	if not self.mountBoneAtt then return end
	local pos = self.cfg.MountBoneOffset or Vector3.new(0.0, 1.68, 0.53)
	local deg = self.cfg.MountBoneEulerDeg or Vector3.new(59.0, 0.0, 0.0)
	local targetCF = CFrame.new(pos) * CFrame.fromEulerAnglesYXZ(math.rad(deg.X), math.rad(deg.Y), math.rad(deg.Z))
	if self.mountBoneAtt.CFrame ~= targetCF then
		self.mountBoneAtt.CFrame = targetCF
	end
end

function DragonMountSync:_stopRiderAnimation()
	if self.riderTrack then
		pcall(function()
			self.riderTrack:Stop(self.cfg.RiderMountedFadeSec or 0.16)
			self.riderTrack:Destroy()
		end)
		self.riderTrack = nil
	end
	if self.riderAnimInst then
		self.riderAnimInst:Destroy()
		self.riderAnimInst = nil
	end
	self.riderAnimator = nil
	self.riderAnimUserId = 0
end

function DragonMountSync:_ensureRiderAnimation(riderUserId)
	local plr = Players:GetPlayerByUserId(riderUserId)
	local char = plr and plr.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local animator = hum and hum:FindFirstChildOfClass("Animator")
	if not animator or hum.Health <= 0 then
		self:_stopRiderAnimation()
		return
	end
	if self.riderTrack and self.riderAnimator == animator and self.riderAnimUserId == riderUserId then
		if not self.riderTrack.IsPlaying then
			self.riderTrack:Play(self.cfg.RiderMountedFadeSec or 0.16, 1, 1)
		end
		return
	end

	self:_stopRiderAnimation()
	local animId = resolveMountedAnimId(self.cfg)
	if not animId then return end

	local animObj = Instance.new("Animation")
	animObj.Name = "WyvernPlayerMountedAnim"
	animObj.AnimationId = animId
	animObj.Parent = animator

	local ok, track = pcall(function()
		return animator:LoadAnimation(animObj)
	end)
	if ok and track then
		track.Looped = true
		track.Priority = Enum.AnimationPriority.Action
		track:Play(self.cfg.RiderMountedFadeSec or 0.16, 1, 1)
		self.riderAnimInst = animObj
		self.riderTrack = track
		self.riderAnimator = animator
		self.riderAnimUserId = riderUserId
	else
		animObj:Destroy()
		warn("[DragonMountSync V042] Error cargando WyvernPlayerMounted: " .. tostring(track))
	end
end

function DragonMountSync:_cleanupReparentedObserver()
	if self.reparentedAtt then
		if self.reparentedAtt.Parent == self.rigRoot and self.hrp and self.hrp.Parent then
			self.reparentedAtt.CFrame = CFrame.new(self.cfg.SaddleLocalOffsetFromHRP)
			self.reparentedAtt.Parent = self.hrp
		end
		self.reparentedAtt = nil
	end
end

function DragonMountSync:_findMountJointInstances()
	local rc = self.hrp and self.hrp:FindFirstChild("WyvernRiderRigidConstraint")
	local att = self.hrp and self.hrp:FindFirstChild("WyvernRiderMountAttachment")
	if not att and self.rigRoot then
		att = self.rigRoot:FindFirstChild("WyvernRiderMountAttachment")
	end
	if not att and rc and rc:IsA("RigidConstraint") and rc.Attachment0 and rc.Attachment0.Parent then
		att = rc.Attachment0
	end
	return att, rc
end

function DragonMountSync:UpdateVisual(riderUserId, isClientDelegatedOwner, mountState)
	if not self.hrp or not self.hrp.Parent then
		self:_stopRiderAnimation()
		return
	end

	local isMounted = (mountState == "MOUNTED") and riderUserId and riderUserId > 0
	if not isMounted then
		self:_stopRiderAnimation()
		self:_cleanupReparentedObserver()
		local att = self.hrp:FindFirstChild("WyvernRiderMountAttachment")
		if att and att:IsA("Attachment") and att.CFrame ~= CFrame.new(self.cfg.SaddleLocalOffsetFromHRP) then
			att.CFrame = CFrame.new(self.cfg.SaddleLocalOffsetFromHRP)
		end
		return
	end

	self:_ensureRiderAnimation(riderUserId)
	self:_applyMountAttachmentCalibration()

	local att, rc = self:_findMountJointInstances()
	if not att or not att:IsA("Attachment") then return end

	if not self.cfg.DynamicMountEnabled or not self.mountBoneAtt or not self.mountBoneAtt.Parent then
		if att.Parent ~= self.hrp then
			att.Parent = self.hrp
		end
		att.CFrame = CFrame.new(self.cfg.SaddleLocalOffsetFromHRP)
		if rc and rc:IsA("RigidConstraint") and rc.Attachment0 ~= att then
			rc.Attachment0 = att
		end
		return
	end

	local rawTargetCF = self.mountBoneAtt.WorldCFrame
	if not isFiniteCFrame(rawTargetCF) then
		return
	end

	-- Proteccion razonable contra desplazamientos imposibles (reemplaza deltaY*0.55 y tope 0.90)
	local hrpCF = self.hrp.CFrame
	local maxDist = self.cfg.MountMaxDistanceFromHRPSecurity or 10.0
	local deltaFromHRP = rawTargetCF.Position - hrpCF.Position
	local safeTargetCF = rawTargetCF
	if deltaFromHRP.Magnitude > maxDist then
		safeTargetCF = CFrame.new(hrpCF.Position + deltaFromHRP.Unit * maxDist) * rawTargetCF.Rotation
	end

	local isLocalRider = (Players.LocalPlayer and Players.LocalPlayer.UserId == riderUserId)
	if isLocalRider then
		if isClientDelegatedOwner then
			if att.Parent ~= self.hrp then
				att.Parent = self.hrp
			end
			att.CFrame = hrpCF:ToObjectSpace(safeTargetCF)
		else
			-- Config A fallback: si HRP pertenece al servidor, acoplar localmente sin alterar HRP del servidor
			if self.rigRoot and self.rigRoot.Parent then
				if att.Parent ~= self.rigRoot then
					att.Parent = self.rigRoot
					self.reparentedAtt = att
				end
				att.CFrame = self.rigRoot.CFrame:ToObjectSpace(safeTargetCF)
			end
		end
	else
		-- Observador remoto: anclar visualmente la cintura al DragonRig local del observador (patron HTTYD)
		if self.rigRoot and self.rigRoot.Parent then
			if att.Parent ~= self.rigRoot then
				att.Parent = self.rigRoot
				self.reparentedAtt = att
			end
			att.CFrame = self.rigRoot.CFrame:ToObjectSpace(safeTargetCF)
		end
	end

	if rc and rc:IsA("RigidConstraint") and rc.Attachment0 ~= att then
		rc.Attachment0 = att
	end
end

function DragonMountSync:Destroy()
	self:_stopRiderAnimation()
	self:_cleanupReparentedObserver()
	self.mountBone = nil
	self.mountBoneAtt = nil
end

return DragonMountSync
