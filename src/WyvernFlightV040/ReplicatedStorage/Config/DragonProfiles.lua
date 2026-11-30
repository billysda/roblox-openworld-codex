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
		MountBoneOffset = Vector3.new(0.0, 1.74, 0.92), -- ligera holgura dorsal sobre espinas cervicales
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
	if wyvernModel.Name == "GranWyvernOscuro" or string.find(wyvernModel.Name, "Oscuro", 1, true) then
		return "Oscuro"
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
	if inst.Name == "wyvernfbx" or inst.Name == "DragonTierraRoblox" or inst.Name == "GranWyvernOscuro" then
		return true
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

return DragonProfiles
