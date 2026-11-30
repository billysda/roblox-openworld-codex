-- MountAuthority.lua
-- Montura autoritativa V040 mediante Attachment + RigidConstraint (reemplaza DT_NeckSeat).
-- Conserva todas las garantias V031: sesion, aislamiento Massless/CollisionGroup, solo tierra y limpieza total.

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local MountAuthority = {}
MountAuthority.__index = MountAuthority

local function setPartCollisionGroupSafe(part, groupName)
	pcall(function()
		part.CollisionGroup = groupName
	end)
end

local function isolateRiderPart(part, savedParts, cgName)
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
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.Massless = true
	setPartCollisionGroupSafe(part, cgName)
end

local function isolateRiderCharacter(char, hum, root, cgName)
	local jumpEnabled = true
	pcall(function()
		jumpEnabled = hum:GetStateEnabled(Enum.HumanoidStateType.Jumping)
	end)

	local saved = {
		AutoRotate = hum.AutoRotate,
		WalkSpeed = hum.WalkSpeed,
		UseJumpPower = hum.UseJumpPower,
		JumpPower = hum.JumpPower,
		JumpHeight = hum.JumpHeight,
		PlatformStand = hum.PlatformStand,
		JumpStateEnabled = jumpEnabled,
		parts = {},
	}

	for _, desc in ipairs(char:GetDescendants()) do
		if desc:IsA("BasePart") then
			isolateRiderPart(desc, saved.parts, cgName)
		end
	end

	hum:Move(Vector3.zero, false)
	hum.Jump = false
	hum.AutoRotate = false
	hum.PlatformStand = false
	hum.WalkSpeed = 0
	hum.JumpPower = 0
	hum.JumpHeight = 0
	hum.Sit = true
	pcall(function()
		hum:SetStateEnabled(Enum.HumanoidStateType.Jumping, false)
	end)

	root.AssemblyLinearVelocity = Vector3.zero
	root.AssemblyAngularVelocity = Vector3.zero
	return saved
end

local function restoreRiderCharacter(char, hum, root, saved)
	if saved and saved.parts then
		for part, props in pairs(saved.parts) do
			if part and part.Parent and part:IsA("BasePart") then
				part.CanCollide = props.CanCollide
				part.CanTouch = props.CanTouch
				part.CanQuery = props.CanQuery
				part.Massless = props.Massless
				setPartCollisionGroupSafe(part, props.CollisionGroup or "Default")
			end
		end
	elseif char and char.Parent then
		for _, desc in ipairs(char:GetDescendants()) do
			if desc:IsA("BasePart") then
				desc.Massless = false
				desc.CanTouch = true
				desc.CanQuery = true
				setPartCollisionGroupSafe(desc, "Default")
				if desc.Name == "HumanoidRootPart" or desc.Name == "Torso" or desc.Name == "UpperTorso" or desc.Name == "LowerTorso" or desc.Name == "Head" then
					desc.CanCollide = true
				end
			end
		end
	end

	if hum and hum.Parent then
		hum.Jump = false
		hum.Sit = false
		if saved then
			hum.AutoRotate = saved.AutoRotate
			hum.PlatformStand = saved.PlatformStand
			hum.UseJumpPower = saved.UseJumpPower
			hum.JumpPower = saved.JumpPower
			hum.JumpHeight = saved.JumpHeight
			hum.WalkSpeed = saved.WalkSpeed
			pcall(function()
				hum:SetStateEnabled(Enum.HumanoidStateType.Jumping, saved.JumpStateEnabled ~= false)
			end)
		else
			hum.AutoRotate = true
			hum.PlatformStand = false
			if hum.WalkSpeed <= 0 then hum.WalkSpeed = 16 end
			if hum.JumpHeight <= 0 then hum.JumpHeight = 7.2 end
			pcall(function()
				hum:SetStateEnabled(Enum.HumanoidStateType.Jumping, true)
			end)
		end
	end

	if root and root.Parent then
		root.AssemblyLinearVelocity = Vector3.zero
		root.AssemblyAngularVelocity = Vector3.zero
	end
end

local function findRiderWaistAttachment(char, riderRoot)
	local lower = char:FindFirstChild("LowerTorso")
	if lower and lower:IsA("BasePart") then
		local att = lower:FindFirstChild("WaistCenterAttachment") or lower:FindFirstChild("RootAttachment")
		if att and att:IsA("Attachment") then
			return att
		end
	end
	local rAtt = riderRoot:FindFirstChild("RootRigAttachment") or riderRoot:FindFirstChildOfClass("Attachment")
	if rAtt then
		return rAtt
	end
	local created = Instance.new("Attachment")
	created.Name = "WyvernFallbackRiderAttachment"
	created.Parent = riderRoot
	return created
end

function MountAuthority.new(config, attrs, wyvern, hrp, dtRoot, dragonHum, prompt, sessionAllocatorFn)
	local self = setmetatable({}, MountAuthority)
	self.cfg = config
	self.attrs = attrs
	self.wyvern = wyvern
	self.hrp = hrp
	self.dtRoot = dtRoot
	self.dragonHum = dragonHum
	self.prompt = prompt
	self.allocateSessionId = sessionAllocatorFn

	self.mountState = "UNMOUNTED"
	self.activeRider = nil
	self.activeChar = nil
	self.activeHum = nil
	self.activeRoot = nil
	self.sessionSeq = 0
	self.activeSessionId = 0
	self.savedRider = nil
	self.sessionConns = {}
	self.cooldowns = {}
	self.mountAttachment = nil
	self.mountConstraint = nil
	self.callbacks = {
		OnMounted = nil,
		OnDismounted = nil,
	}

	self:PublishAttributes()
	return self
end

function MountAuthority:IsMounted()
	return self.mountState == "MOUNTED" and self.activeRider ~= nil and self.activeSessionId > 0
end

function MountAuthority:PublishAttributes()
	if not self.dtRoot or not self.dtRoot.Parent then return end
	local a = self.attrs
	self.dtRoot:SetAttribute(a.MountState, self.mountState)
	self.dtRoot:SetAttribute(a.MountSessionId, self.activeSessionId)
	self.dtRoot:SetAttribute(a.RiderUserId, self.activeRider and self.activeRider.UserId or 0)
	self.dtRoot:SetAttribute(a.RiderName, self.activeRider and self.activeRider.Name or "")
	self.dtRoot:SetAttribute(a.ActiveMountConnections, #self.sessionConns)
end

function MountAuthority:_disconnectSessionConns()
	for i = #self.sessionConns, 1, -1 do
		local c = self.sessionConns[i]
		self.sessionConns[i] = nil
		if c and c.Connected then
			c:Disconnect()
		end
	end
end

function MountAuthority:EnforceServerOwnership()
	if not self.hrp or not self.hrp.Parent or self.hrp.Anchored then return end
	pcall(function()
		self.hrp:SetNetworkOwner(nil)
	end)
end

function MountAuthority:ApplyConfiguredOwnership()
	if not self.hrp or not self.hrp.Parent or self.hrp.Anchored then return end
	local authMode = (self.dtRoot and self.dtRoot:GetAttribute(self.attrs.PhysicsAuthorityMode)) or self.cfg.PhysicsAuthorityMode
	if authMode == "ClientDelegated" and self:IsMounted() then
		local ok = pcall(function()
			self.hrp:SetNetworkOwner(self.activeRider)
		end)
		if not ok then
			self:EnforceServerOwnership()
		end
	else
		self:EnforceServerOwnership()
	end
end

function MountAuthority:FindSafeDismountCFrame(character)
	if not self.hrp or not self.hrp.Parent then
		return nil, "MISSING_ROOT"
	end
	local look = self.hrp.CFrame.LookVector
	local flatFwd = Vector3.new(look.X, 0, look.Z)
	flatFwd = (flatFwd.Magnitude > 0.01) and flatFwd.Unit or Vector3.new(0, 0, -1)
	local baseCF = CFrame.lookAt(self.hrp.Position, self.hrp.Position + flatFwd, Vector3.yAxis)

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local excl = { self.wyvern }
	if character and character.Parent then
		table.insert(excl, character)
	end
	params.FilterDescendantsInstances = excl
	params.RespectCanCollide = true
	params.IgnoreWater = true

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
		local floorHit = Workspace:Raycast(probePos + Vector3.new(0, 8, 0), Vector3.new(0, -32, 0), params)
		if floorHit and floorHit.Normal.Y >= 0.65 then
			local headHit = Workspace:Raycast(floorHit.Position + Vector3.new(0, 0.6, 0), Vector3.new(0, 5.5, 0), params)
			if not headHit then
				local standPos = floorHit.Position + Vector3.new(0, 3.2, 0)
				return CFrame.lookAt(standPos, standPos + flatFwd, Vector3.yAxis), nil
			end
		end
	end
	return nil, "NO_SAFE_GROUND"
end

function MountAuthority:CanSafelyDismountOnGround(motionState)
	if motionState ~= "GROUNDED_IDLE" and motionState ~= "GROUNDED_RUN" then
		return false, nil, "AIRBORNE"
	end
	if self.hrp and self.hrp.Parent and math.abs(self.hrp.AssemblyLinearVelocity.Y) > 10.0 then
		return false, nil, "VERTICAL_VELOCITY"
	end
	local safeCF, err = self:FindSafeDismountCFrame(self.activeChar)
	if not safeCF then
		return false, nil, err or "NO_SAFE_GROUND"
	end
	return true, safeCF, nil
end

function MountAuthority:Mount(player)
	if self.mountState ~= "UNMOUNTED" or self.activeRider ~= nil then
		return false, "BUSY"
	end
	if not self.wyvern or not self.wyvern.Parent or not self.hrp or not self.hrp.Parent then
		return false, "WYVERN_UNAVAILABLE"
	end
	if self.dragonHum and self.dragonHum.Health <= 0 then
		return false, "WYVERN_DEAD"
	end
	if not player or not player:IsDescendantOf(Players) then
		return false, "INVALID_PLAYER"
	end
	if self.cooldowns[player] and os.clock() < self.cooldowns[player] then
		return false, "COOLDOWN"
	end

	local char = player.Character
	local rHum = char and char:FindFirstChildOfClass("Humanoid")
	local rRoot = char and char:FindFirstChild("HumanoidRootPart")
	if not char or not char:IsDescendantOf(Workspace) or not rHum or rHum.Health <= 0 or not rRoot or not rRoot:IsA("BasePart") then
		return false, "CHARACTER_NOT_READY"
	end
	if rHum:GetState() == Enum.HumanoidStateType.Dead or rHum.SeatPart ~= nil then
		return false, "UNAVAILABLE_STATE"
	end

	local promptWorld = (self.prompt and self.prompt.Parent and self.prompt.Parent:IsA("Attachment"))
		and self.prompt.Parent.WorldPosition
		or self.hrp.Position
	local maxDist = (self.prompt and self.prompt.MaxActivationDistance or self.cfg.MountPromptDistance) + self.cfg.MountInteractionMargin
	if math.min((rRoot.Position - promptWorld).Magnitude, (rRoot.Position - self.hrp.Position).Magnitude) > maxDist then
		return false, "TOO_FAR"
	end

	self.mountState = "MOUNTING"
	if self.prompt then self.prompt.Enabled = false end
	if self.allocateSessionId then
		self.activeSessionId = self.allocateSessionId()
		self.sessionSeq = self.activeSessionId
	else
		self.sessionSeq += 1
		self.activeSessionId = self.sessionSeq
	end
	self.activeRider = player
	self.activeChar = char
	self.activeHum = rHum
	self.activeRoot = rRoot
	self:PublishAttributes()

	self.savedRider = isolateRiderCharacter(char, rHum, rRoot, self.cfg.CollisionGroupRider)

	if self.mountConstraint then self.mountConstraint:Destroy(); self.mountConstraint = nil end
	if self.mountAttachment then self.mountAttachment:Destroy(); self.mountAttachment = nil end

	local mAtt = Instance.new("Attachment")
	mAtt.Name = "WyvernRiderMountAttachment"
	mAtt.Position = self.cfg.SaddleLocalOffsetFromHRP
	mAtt.Parent = self.hrp
	self.mountAttachment = mAtt

	local waistAtt = findRiderWaistAttachment(char, rRoot)
	char:PivotTo(CFrame.new(mAtt.WorldPosition) * self.hrp.CFrame.Rotation)

	local rc = Instance.new("RigidConstraint")
	rc.Name = "WyvernRiderRigidConstraint"
	rc.Attachment0 = mAtt
	rc.Attachment1 = waistAtt
	rc.Parent = self.hrp
	self.mountConstraint = rc

	table.insert(self.sessionConns, rHum.Died:Connect(function()
		if self.mountState == "MOUNTED" and self.activeRider == player then
			self:Dismount("rider_died", true)
		end
	end))
	table.insert(self.sessionConns, player.CharacterRemoving:Connect(function(remChar)
		if self.mountState == "MOUNTED" and self.activeRider == player and (not remChar or remChar == char) then
			self:Dismount("character_removing", true)
		end
	end))
	table.insert(self.sessionConns, char.AncestryChanged:Connect(function()
		if self.mountState == "MOUNTED" and self.activeRider == player and not char:IsDescendantOf(Workspace) then
			self:Dismount("character_ancestry_lost", true)
		end
	end))
	table.insert(self.sessionConns, char.DescendantAdded:Connect(function(desc)
		if (self.mountState == "MOUNTING" or self.mountState == "MOUNTED") and self.activeRider == player and desc:IsA("BasePart") and self.savedRider then
			isolateRiderPart(desc, self.savedRider.parts, self.cfg.CollisionGroupRider)
		end
	end))
	table.insert(self.sessionConns, rHum:GetPropertyChangedSignal("Sit"):Connect(function()
		if self.mountState == "MOUNTED" and self.activeRider == player and not rHum.Sit then
			rHum.Jump = false
			rHum.Sit = true
		end
	end))

	self.mountState = "MOUNTED"
	self.dtRoot:SetAttribute(self.attrs.MountCreatedAt, Workspace:GetServerTimeNow())
	player:SetAttribute("WyvernMounted", true)
	player:SetAttribute("WyvernMountSessionId", self.activeSessionId)
	self:PublishAttributes()
	self:ApplyConfiguredOwnership()

	if self.callbacks.OnMounted then
		self.callbacks.OnMounted(player, char, self.activeSessionId)
	end
	return true, self.activeSessionId
end

function MountAuthority:Dismount(reason, skipSafeTeleport, overrideSafeCF)
	if self.mountState == "UNMOUNTED" or self.mountState == "DISMOUNTING" then
		return false
	end

	local rider = self.activeRider
	local char = self.activeChar or (rider and rider.Character)
	local hum = self.activeHum or (char and char:FindFirstChildOfClass("Humanoid"))
	local rRoot = self.activeRoot or (char and char:FindFirstChild("HumanoidRootPart"))
	local saved = self.savedRider

	self.mountState = "DISMOUNTING"
	self.activeRider = nil
	self.activeChar = nil
	self.activeHum = nil
	self.activeRoot = nil
	self.savedRider = nil
	self.activeSessionId = 0
	self:_disconnectSessionConns()
	self:PublishAttributes()

	if self.mountConstraint then
		self.mountConstraint:Destroy()
		self.mountConstraint = nil
	end
	if self.mountAttachment then
		self.mountAttachment:Destroy()
		self.mountAttachment = nil
	end

	restoreRiderCharacter(char, hum, rRoot, saved)

	if not skipSafeTeleport and char and char:IsDescendantOf(Workspace) and hum and hum.Parent and hum.Health > 0 then
		local targetCF = overrideSafeCF or self:FindSafeDismountCFrame(char)
		if not targetCF and self.hrp and self.hrp.Parent then
			targetCF = CFrame.new(self.hrp.Position + Vector3.new(9, 2, 0))
		end
		if targetCF then
			char:PivotTo(targetCF)
			if rRoot and rRoot.Parent then
				rRoot.AssemblyLinearVelocity = Vector3.zero
				rRoot.AssemblyAngularVelocity = Vector3.zero
			end
		end
	end

	self:EnforceServerOwnership()

	if rider then
		self.cooldowns[rider] = os.clock() + self.cfg.RemountCooldownSec
		if rider.Parent then
			rider:SetAttribute("WyvernMounted", false)
			rider:SetAttribute("WyvernMountSessionId", 0)
		end
	end

	self.mountState = "UNMOUNTED"
	self:PublishAttributes()

	local wyvOk = self.wyvern and self.wyvern:IsDescendantOf(Workspace)
		and self.hrp and self.hrp.Parent == self.wyvern
		and self.dragonHum and self.dragonHum.Health > 0
	if self.prompt then
		self.prompt.Enabled = (wyvOk == true)
	end

	if self.callbacks.OnDismounted then
		self.callbacks.OnDismounted(reason, rider)
	end
	return true
end

function MountAuthority:ClearCooldown(player)
	self.cooldowns[player] = nil
end

return MountAuthority
