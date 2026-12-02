-- DragonProfiles.lua
-- V044: Registro centralizado de perfiles por variante de dragon (Tierra, Oscuro, futuras variantes).
-- Permite compartir todos los controladores fisicos y visuales sin duplicar codigo ni mezclar estados.

local WyvernV040Config = require(script.Parent.WyvernV040Config)

local DragonProfiles = {}

local function deepCopy(val)
	if type(val) ~= "table" then
		return val
	end
	local copy = {}
	for k, v in pairs(val) do
		copy[k] = deepCopy(v)
	end
	return copy
end

local function mergeTables(base, overrides)
	local out = deepCopy(base)
	if type(overrides) ~= "table" then
		return out
	end
	for k, v in pairs(overrides) do
		if type(v) == "table" and type(out[k]) == "table" then
			out[k] = mergeTables(out[k], v)
		else
			out[k] = deepCopy(v)
		end
	end
	return out
end

DragonProfiles.Profiles = {
	Tierra = {
		VariantId = "Tierra",
		DisplayName = "Gran Wyvern Tierra",
		WyvernModelName = "wyvernfbx",
		VisualTemplateName = "WyvernVisualRig",
		ExpectedRigScale = 0.051186606288,
		Animations = {
			Idle1 = "", -- Local: ReplicatedStorage.WyvernV040.Assets.WyvernIdle1
			Idle2 = "rbxassetid://75734758471783",
			Run = "rbxassetid://100248502571220",
			FlightLoop = "rbxassetid://96071143174783",
		},
		LocalKeyframeAssets = {
			Idle1 = "WyvernIdle1",
		},
		ColliderSize = Vector3.new(5.6, 2.8, 8.4),
		GroundHipHeight = 2.50,
		VisualRootOffsetFromHRP = Vector3.new(0, -3.1151695, 3.4006238),
		SaddleLocalOffsetFromHRP = Vector3.new(0, 5.45, -3.10),
		PromptLocalOffsetFromHRP = Vector3.new(0, 4.2, -3.10),
		MountParentBoneName = "Cuello_1_025",
		MountFallbackBoneName = "Pecho_3_024",
		MountBoneOffset = Vector3.new(0.0, 1.62, 0.88),
		MountBoneEulerDeg = Vector3.new(57.0, 0.0, 0.0),
		HeadIKEndEffectorOffsetDeg = Vector3.new(112.0, 0.0, 0.0),
		TailBoneNames = {
			"Cola_1_076",
			"Cola_2_077",
			"Cola_3_078",
			"Cola_4_079",
			"Cola_5_080",
			"Cola_6_081",
			"Cola_7_082",
		},
	},

	Oscuro = {
		VariantId = "Oscuro",
		DisplayName = "Gran Wyvern Oscuro",
		WyvernModelName = "GranWyvernOscuro",
		VisualTemplateName = "WyvernOscuroVisualRig",
		ExpectedRigScale = 0.051186606288, -- verificable tras importar FBX en Studio
		Animations = {
			Idle1 = "", -- Local mientras no tenga AssetId permanente
			Idle2 = "",
			Run = "",
			FlightLoop = "",
		},
		LocalKeyframeAssets = {
			Idle1 = "WyvernOscuro_Idle1",
			Idle2 = "WyvernOscuro_Idle2",
			Run = "WyvernOscuro_Run",
			FlightLoop = "WyvernOscuro_FlightLoop",
		},
		ColliderSize = Vector3.new(5.6, 2.8, 8.4),
		GroundHipHeight = 2.50,
		VisualRootOffsetFromHRP = Vector3.new(0, -3.1151695, 3.4006238),
		SaddleLocalOffsetFromHRP = Vector3.new(0, 5.55, -3.10),
		PromptLocalOffsetFromHRP = Vector3.new(0, 4.3, -3.10),
		MountParentBoneName = "Cuello_1_025",
		MountFallbackBoneName = "Pecho_3_024",
		MountBoneOffset = Vector3.new(0.0, 1.88, 0.78), -- ligera holgura dorsal sobre espinas cervicales
		MountBoneEulerDeg = Vector3.new(57.0, 0.0, 0.0),
		-- Cabeza_028 en Oscuro: eje +Y apunta +12 deg respecto horizonte (frente a -27.7 deg en Tierra -> +105 deg alinea -Z al frente)
		HeadIKEndEffectorOffsetDeg = Vector3.new(105.0, 0.0, 0.0),
		TailBoneNames = {
			"Cola_1_076",
			"Cola_2_077",
			"Cola_3_078",
			"Cola_4_079",
			"Cola_5_080",
			"Cola_6_081",
			"Cola_7_082",
		},
	},

	Fuego = {
		VariantId = "Fuego",
		DisplayName = "Gran Wyvern Fuego",
		WyvernModelName = "GranWyvernFuego",
		VisualTemplateName = "WyvernFuegoVisualRig",
		ExpectedRigScale = 0.051186606288,
		Animations = { Idle1 = "", Idle2 = "", Run = "", FlightLoop = "" },
		LocalKeyframeAssets = {
			Idle1 = "WyvernFuego_Idle1",
			Idle2 = "WyvernFuego_Idle2",
			Run = "WyvernFuego_Run",
			FlightLoop = "WyvernFuego_FlightLoop",
		},
		ColliderSize = Vector3.new(5.6, 2.8, 8.4),
		GroundHipHeight = 2.50,
		VisualRootOffsetFromHRP = Vector3.new(0, -3.1151695, 3.4006238),
		SaddleLocalOffsetFromHRP = Vector3.new(0, 5.50, -3.10),
		PromptLocalOffsetFromHRP = Vector3.new(0, 4.25, -3.10),
		MountParentBoneName = "Cuello_1_025",
		MountFallbackBoneName = "Pecho_3_024",
		MountBoneOffset = Vector3.new(0.0, 1.76, 0.82),
		MountBoneEulerDeg = Vector3.new(57.0, 0.0, 0.0),
		HeadIKEndEffectorOffsetDeg = Vector3.new(100.0, 0.0, 0.0),
		TailBoneNames = {
			"Cola_1_076", "Cola_2_077", "Cola_3_078", "Cola_4_079",
			"Cola_5_080", "Cola_6_081", "Cola_7_082",
		},
	},

	Bosque = {
		VariantId = "Bosque",
		DisplayName = "Gran Wyvern Bosque",
		WyvernModelName = "GranWyvernBosque",
		VisualTemplateName = "WyvernBosqueVisualRig",
		ExpectedRigScale = 0.051186606288,
		Animations = { Idle1 = "", Idle2 = "", Run = "", FlightLoop = "" },
		LocalKeyframeAssets = {
			Idle1 = "WyvernBosque_Idle1",
			Idle2 = "WyvernBosque_Idle2",
			Run = "WyvernBosque_Run",
			FlightLoop = "WyvernBosque_FlightLoop",
		},
		ColliderSize = Vector3.new(5.6, 2.8, 8.4),
		GroundHipHeight = 2.50,
		VisualRootOffsetFromHRP = Vector3.new(0, -3.1151695, 3.4006238),
		SaddleLocalOffsetFromHRP = Vector3.new(0, 5.55, -3.10),
		PromptLocalOffsetFromHRP = Vector3.new(0, 4.30, -3.10),
		MountParentBoneName = "Cuello_1_025",
		MountFallbackBoneName = "Pecho_3_024",
		MountBoneOffset = Vector3.new(0.0, 1.88, 0.78),
		MountBoneEulerDeg = Vector3.new(57.0, 0.0, 0.0),
		HeadIKEndEffectorOffsetDeg = Vector3.new(101.0, 0.0, 0.0),
		TailBoneNames = {
			"Cola_1_086", "Cola_2_087", "Cola_3_088", "Cola_4_089",
			"Cola_5_090", "Cola_6_091", "Cola_7_092",
		},
	},

	Rayo = {
		VariantId = "Rayo",
		DisplayName = "Gran Wyvern Rayo",
		WyvernModelName = "GranWyvernRayo",
		VisualTemplateName = "WyvernRayoVisualRig",
		ExpectedRigScale = 0.051186606288,
		Animations = { Idle1 = "", Idle2 = "", Run = "", FlightLoop = "" },
		LocalKeyframeAssets = {
			Idle1 = "WyvernRayo_Idle1",
			Idle2 = "WyvernRayo_Idle2",
			Run = "WyvernRayo_Run",
			FlightLoop = "WyvernRayo_FlightLoop",
		},
		ColliderSize = Vector3.new(5.6, 2.8, 8.4),
		GroundHipHeight = 2.50,
		VisualRootOffsetFromHRP = Vector3.new(0, -3.1151695, 3.4006238),
		SaddleLocalOffsetFromHRP = Vector3.new(0, 5.50, -3.10),
		PromptLocalOffsetFromHRP = Vector3.new(0, 4.25, -3.10),
		MountParentBoneName = "Cuello_1_025",
		MountFallbackBoneName = "Pecho_3_024",
		MountBoneOffset = Vector3.new(0.0, 1.76, 0.82),
		MountBoneEulerDeg = Vector3.new(57.0, 0.0, 0.0),
		HeadIKEndEffectorOffsetDeg = Vector3.new(136.0, 0.0, 0.0),
		TailBoneNames = {
			"Cola_1_076", "Cola_2_077", "Cola_3_078", "Cola_4_079",
			"Cola_5_080", "Cola_6_081", "Cola_7_082",
		},
	},

	Viento = {
		VariantId = "Viento",
		DisplayName = "Gran Wyvern Viento",
		WyvernModelName = "GranWyvernViento",
		VisualTemplateName = "WyvernVientoVisualRig",
		ExpectedRigScale = 0.051186606288,
		Animations = { Idle1 = "", Idle2 = "", Run = "", FlightLoop = "" },
		LocalKeyframeAssets = {
			Idle1 = "WyvernViento_Idle1",
			Idle2 = "WyvernViento_Idle2",
			Run = "WyvernViento_Run",
			FlightLoop = "WyvernViento_FlightLoop",
		},
		ColliderSize = Vector3.new(5.6, 2.8, 8.4),
		GroundHipHeight = 2.50,
		VisualRootOffsetFromHRP = Vector3.new(0, -3.1151695, 3.4006238),
		SaddleLocalOffsetFromHRP = Vector3.new(0, 5.50, -3.10),
		PromptLocalOffsetFromHRP = Vector3.new(0, 4.25, -3.10),
		MountParentBoneName = "Cuello_1_025",
		MountFallbackBoneName = "Pecho_3_024",
		MountBoneOffset = Vector3.new(0.0, 1.74, 0.84),
		MountBoneEulerDeg = Vector3.new(57.0, 0.0, 0.0),
		HeadIKEndEffectorOffsetDeg = Vector3.new(110.0, 0.0, 0.0),
		TailBoneNames = {
			"Cola_1_077", "Cola_2_078", "Cola_3_079", "Cola_4_080",
			"Cola_5_081", "Cola_6_082", "Cola_7_083",
		},
	},

	Hielo = {
		VariantId = "Hielo",
		DisplayName = "Gran Wyvern Hielo",
		WyvernModelName = "GranWyvernHielo",
		VisualTemplateName = "WyvernHieloVisualRig",
		ExpectedRigScale = 0.051186606288,
		Animations = { Idle1 = "", Idle2 = "", Run = "", FlightLoop = "" },
		LocalKeyframeAssets = {
			Idle1 = "WyvernHielo_Idle1",
			Idle2 = "WyvernHielo_Idle2",
			Run = "WyvernHielo_Run",
			FlightLoop = "WyvernHielo_FlightLoop",
		},
		ColliderSize = Vector3.new(5.6, 2.8, 8.4),
		GroundHipHeight = 2.50,
		VisualRootOffsetFromHRP = Vector3.new(0, -3.1151695, 3.4006238),
		SaddleLocalOffsetFromHRP = Vector3.new(0, 5.50, -3.10),
		PromptLocalOffsetFromHRP = Vector3.new(0, 4.25, -3.10),
		MountParentBoneName = "Cuello_1_025",
		MountFallbackBoneName = "Pecho_3_024",
		MountBoneOffset = Vector3.new(0.0, 1.76, 0.82),
		MountBoneEulerDeg = Vector3.new(57.0, 0.0, 0.0),
		HeadIKEndEffectorOffsetDeg = Vector3.new(100.0, 0.0, 0.0),
		TailBoneNames = {
			"Cola_1_076", "Cola_2_077", "Cola_3_078", "Cola_4_079",
			"Cola_5_080", "Cola_6_081", "Cola_7_082",
		},
	},

	Luz = {
		VariantId = "Luz",
		DisplayName = "Gran Wyvern Luz",
		WyvernModelName = "GranWyvernLuz",
		VisualTemplateName = "WyvernLuzVisualRig",
		ExpectedRigScale = 0.051186606288,
		Animations = { Idle1 = "", Idle2 = "", Run = "", FlightLoop = "" },
		LocalKeyframeAssets = {
			Idle1 = "WyvernLuz_Idle1",
			Idle2 = "WyvernLuz_Idle2",
			Run = "WyvernLuz_Run",
			FlightLoop = "WyvernLuz_FlightLoop",
		},
		ColliderSize = Vector3.new(5.6, 2.8, 8.4),
		GroundHipHeight = 2.50,
		VisualRootOffsetFromHRP = Vector3.new(0, -3.1151695, 3.4006238),
		SaddleLocalOffsetFromHRP = Vector3.new(0, 5.50, -3.10),
		PromptLocalOffsetFromHRP = Vector3.new(0, 4.25, -3.10),
		MountParentBoneName = "Cuello_1_025",
		MountFallbackBoneName = "Pecho_3_024",
		MountBoneOffset = Vector3.new(0.0, 1.74, 0.84),
		MountBoneEulerDeg = Vector3.new(57.0, 0.0, 0.0),
		HeadIKEndEffectorOffsetDeg = Vector3.new(125.0, 0.0, 0.0),
		TailBoneNames = {
			"Cola_1_075", "Cola_2_076", "Cola_3_077", "Cola_4_078",
			"Cola_5_079", "Cola_6_080", "Cola_7_081",
		},
	},
}

local resolvedCache = {}

function DragonProfiles.ResolveVariantId(wyvernModel)
	if not wyvernModel then
		return "Tierra"
	end
	local attr = wyvernModel:GetAttribute("Wyvern_VariantId")
	if type(attr) == "string" and DragonProfiles.Profiles[attr] then
		return attr
	end
	local dtRoot = wyvernModel:FindFirstChild("DT_Root")
	local dtAttr = dtRoot and dtRoot:GetAttribute("Wyvern_VariantId")
	if type(dtAttr) == "string" and DragonProfiles.Profiles[dtAttr] then
		return dtAttr
	end
	for variantId, profile in pairs(DragonProfiles.Profiles) do
		if variantId ~= "Tierra" then
			if wyvernModel.Name == profile.WyvernModelName or string.find(wyvernModel.Name, variantId, 1, true) then
				return variantId
			end
		end
	end
	return "Tierra"
end

function DragonProfiles.GetConfigForVariant(variantId)
	local key = (type(variantId) == "string" and DragonProfiles.Profiles[variantId]) and variantId or "Tierra"
	if resolvedCache[key] then
		return resolvedCache[key]
	end
	local cfg = mergeTables(WyvernV040Config, DragonProfiles.Profiles[key])
	resolvedCache[key] = cfg
	return cfg
end

function DragonProfiles.GetConfigForModel(wyvernModel)
	return DragonProfiles.GetConfigForVariant(DragonProfiles.ResolveVariantId(wyvernModel))
end

function DragonProfiles.IsDragonModel(inst)
	if not inst or not inst:IsA("Model") then
		return false
	end
	if inst:GetAttribute("Wyvern_IsDragon") == true then
		return true
	end
	if inst.Name == "wyvernfbx" or inst.Name == "DragonTierraRoblox" then
		return true
	end
	for _, profile in pairs(DragonProfiles.Profiles) do
		if inst.Name == profile.WyvernModelName then
			return true
		end
	end
	local dtRoot = inst:FindFirstChild("DT_Root")
	local hrp = inst:FindFirstChild("HumanoidRootPart")
	if dtRoot and hrp and inst:GetAttribute("Wyvern_VariantId") ~= nil then
		return true
	end
	return false
end

function DragonProfiles.ClearCache()
	table.clear(resolvedCache)
end

-- V047: Fabrica unica reutilizable para instanciar entidades fisicas desacopladas desde DragonProfiles.
-- No duplica plantillas visuales ni KeyframeSequences; DragonRigReplicator clona el VisualRig compartido en cliente.
function DragonProfiles.CreatePhysicalEntity(variantId, spawnCFrame, options)
	local opts = type(options) == "table" and options or {}
	local resolvedId = (type(variantId) == "string" and DragonProfiles.Profiles[variantId]) and variantId or "Tierra"
	local cfg = DragonProfiles.GetConfigForVariant(resolvedId)

	local model = Instance.new("Model")
	model.Name = opts.modelName or string.format("WildWyvern_%s_%s", resolvedId, tostring(opts.entityId or "01"):sub(1, 8))

	local hrp = Instance.new("Part")
	hrp.Name = "HumanoidRootPart"
	hrp.Size = cfg.ColliderSize or Vector3.new(5.6, 2.8, 8.4)
	hrp.Transparency = 1
	hrp.CanCollide = true
	hrp.CanTouch = true
	hrp.CanQuery = true
	hrp.Massless = false
	hrp.Anchored = false
	hrp.CFrame = spawnCFrame or CFrame.new(0, 10, 0)
	hrp.Parent = model

	local dtRoot = Instance.new("Part")
	dtRoot.Name = "DT_Root"
	dtRoot.Size = Vector3.new(6, 4, 8)
	dtRoot.Transparency = 1
	dtRoot.CanCollide = false
	dtRoot.CanTouch = false
	dtRoot.CanQuery = false
	dtRoot.Massless = true
	dtRoot.Anchored = false
	dtRoot.CFrame = hrp.CFrame
	dtRoot.Parent = model

	local weld = Instance.new("WeldConstraint")
	weld.Name = "DT_RootWeld"
	weld.Part0 = hrp
	weld.Part1 = dtRoot
	weld.Parent = dtRoot

	local hum = Instance.new("Humanoid")
	hum.Name = "Humanoid"
	hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	hum.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	hum.RigType = Enum.HumanoidRigType.R15
	hum.RequiresNeck = false
	hum.AutomaticScalingEnabled = false
	hum.AutoRotate = false
	hum.HipHeight = cfg.GroundHipHeight or 2.5
	hum.Parent = model

	model.PrimaryPart = hrp
	model:SetAttribute("Wyvern_IsDragon", true)
	model:SetAttribute("Wyvern_VariantId", resolvedId)
	dtRoot:SetAttribute("Wyvern_VariantId", resolvedId)

	if opts.entityId then
		model:SetAttribute("Wyvern_EntityId", opts.entityId)
		dtRoot:SetAttribute("Wyvern_EntityId", opts.entityId)
	end
	if opts.authorityMode then
		dtRoot:SetAttribute("Wyvern_AuthorityMode", opts.authorityMode)
	end
	if opts.ownershipState then
		model:SetAttribute("Wyvern_OwnershipState", opts.ownershipState)
		dtRoot:SetAttribute("Wyvern_OwnershipState", opts.ownershipState)
	end
	if opts.controlState then
		model:SetAttribute("Wyvern_ControlState", opts.controlState)
		dtRoot:SetAttribute("Wyvern_ControlState", opts.controlState)
	end
	if opts.ownerUserId ~= nil then
		model:SetAttribute("Wyvern_OwnerUserId", opts.ownerUserId)
		dtRoot:SetAttribute("Wyvern_OwnerUserId", opts.ownerUserId)
	end
	if opts.habitatId ~= nil then
		model:SetAttribute("Wyvern_HabitatId", opts.habitatId)
		dtRoot:SetAttribute("Wyvern_HabitatId", opts.habitatId)
	end
	if opts.temperament ~= nil then
		dtRoot:SetAttribute("Wyvern_Temperament", opts.temperament)
		dtRoot:SetAttribute("Wyvern_Temperament", opts.temperament)
	end
	if opts.allowFlight ~= nil then
		model:SetAttribute("Wyvern_AllowFlight", opts.allowFlight == true)
		dtRoot:SetAttribute("Wyvern_AllowFlight", opts.allowFlight == true)
	end

	return model
end

return DragonProfiles
