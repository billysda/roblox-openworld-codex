-- DragonRigReplicator.lua
-- V044: Instancia localmente el rig visual por variante de dragon (Tierra, Oscuro, etc.) con culling y ciclo de vida independientes.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local wyvV040 = ReplicatedStorage:WaitForChild("WyvernV040")
local DragonProfiles = require(wyvV040.Config.DragonProfiles)
local DragonDynamics = require(script.Parent.DragonDynamics)

local DragonRigReplicator = {}
DragonRigReplicator.__index = DragonRigReplicator

local function sanitizeVisualRig(rig)
	local rootPart = rig:FindFirstChild("RootPart")
	if rootPart and rootPart:IsA("BasePart") then
		rig.PrimaryPart = rootPart
	end
	for _, desc in ipairs(rig:GetDescendants()) do
		if desc:IsA("BasePart") then
			desc.CanCollide = false
			desc.CanTouch = false
			desc.CanQuery = false
			desc.Massless = true
			desc.Anchored = (desc == rig.PrimaryPart)
		end
	end
end

function DragonRigReplicator.new()
	local self = setmetatable({}, DragonRigReplicator)
	self.entries = {}
	self.assets = wyvV040:WaitForChild("Assets", 15)
	return self
end

function DragonRigReplicator:AttachToDragon(wyvernModel)
	if self.entries[wyvernModel] then return end
	if not wyvernModel or not wyvernModel:IsDescendantOf(Workspace) then return end

	local cfg = DragonProfiles.GetConfigForModel(wyvernModel)
	local templateName = cfg.VisualTemplateName or "WyvernVisualRig"
	local template = self.assets and (self.assets:FindFirstChild(templateName) or self.assets:WaitForChild(templateName, 3))
	if not template then
		warn(string.format("[DragonRigReplicator V044] Plantilla visual '%s' no encontrada aun para %s", tostring(templateName), wyvernModel.Name))
		return
	end

	local hrp = wyvernModel:WaitForChild("HumanoidRootPart", 10)
	local dtRoot = wyvernModel:WaitForChild("DT_Root", 10)
	if not hrp or not dtRoot then return end

	local oldRig = wyvernModel:FindFirstChild("DragonRig")
	if oldRig then oldRig:Destroy() end

	local rigClone = template:Clone()
	rigClone.Name = "DragonRig"
	local targetScale = (cfg.ExpectedRigScale and cfg.ExpectedRigScale > 0) and cfg.ExpectedRigScale or wyvernModel:GetScale()
	if math.abs(rigClone:GetScale() - targetScale) > 1e-4 then
		warn(string.format("[DragonRigReplicator V044] Ajustando escala visual %.6f -> %.6f en %s", rigClone:GetScale(), targetScale, wyvernModel.Name))
		local scaledShell = Instance.new("Model")
		scaledShell.Name = "DragonRig"
		scaledShell:ScaleTo(targetScale)
		for _, ch in ipairs(rigClone:GetChildren()) do
			ch.Parent = scaledShell
		end
		scaledShell.PrimaryPart = scaledShell:FindFirstChild("RootPart")
		rigClone:Destroy()
		rigClone = scaledShell
	end
	sanitizeVisualRig(rigClone)
	if rigClone.PrimaryPart then
		rigClone.PrimaryPart.CFrame = hrp.CFrame * CFrame.new(cfg.VisualRootOffsetFromHRP)
	end
	rigClone.Parent = wyvernModel

	local dynamics = DragonDynamics.new(cfg, wyvernModel, hrp, dtRoot, rigClone)
	local entry = {
		model = wyvernModel,
		hrp = hrp,
		cfg = cfg,
		dynamics = dynamics,
		visible = true,
		conns = {},
	}

	table.insert(entry.conns, wyvernModel.AncestryChanged:Connect(function()
		if not wyvernModel:IsDescendantOf(Workspace) then
			self:DetachDragon(wyvernModel)
		end
	end))

	self.entries[wyvernModel] = entry
end

function DragonRigReplicator:DetachDragon(wyvernModel)
	local entry = self.entries[wyvernModel]
	if not entry then return end
	self.entries[wyvernModel] = nil
	for _, c in ipairs(entry.conns) do
		if c and c.Connected then c:Disconnect() end
	end
	entry.dynamics:Destroy()
end

function DragonRigReplicator:StepCulling()
	local cam = Workspace.CurrentCamera
	local origin = cam and cam.CFrame.Position or nil
	if not origin then
		local ch = Players.LocalPlayer.Character
		origin = ch and ch.PrimaryPart and ch.PrimaryPart.Position or nil
	end
	if not origin then return end

	for _, entry in pairs(self.entries) do
		if entry.hrp and entry.hrp.Parent then
			local dist = (entry.hrp.Position - origin).Magnitude
			local hideD = entry.cfg.VisualCullHideDistance or 4000
			local showD = entry.cfg.VisualCullShowDistance or 3600
			if entry.visible and dist > hideD then
				entry.visible = false
				entry.dynamics:SetVisible(false)
			elseif not entry.visible and dist < showD then
				entry.visible = true
				entry.dynamics:SetVisible(true)
			end
		end
	end
end

function DragonRigReplicator:StepPreSimulation(dt)
	for _, entry in pairs(self.entries) do
		entry.dynamics:StepPreSimulation(dt)
	end
end

function DragonRigReplicator:StepRender(dt)
	for _, entry in pairs(self.entries) do
		entry.dynamics:StepRender(dt)
	end
end

function DragonRigReplicator:DestroyAll()
	for model in pairs(self.entries) do
		self:DetachDragon(model)
	end
end

return DragonRigReplicator
