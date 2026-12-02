-- HabitatService.lua
-- V047: Registro y configuracion de territorios salvajes desde Workspace.DragonHabitats + CollectionService.

local CollectionService = game:GetService("CollectionService")
local Workspace = game:GetService("Workspace")

local HabitatService = {}
HabitatService.__index = HabitatService

HabitatService.TAG_NAME = "DragonHabitat"
HabitatService.BEHAVIOR = table.freeze({
	Idle = NumberRange.new(8, 25),
	Wander = NumberRange.new(10, 30),
	AirPatrol = NumberRange.new(15, 35),
	FlightChance = 0.30,
	FlightRest = 20,
	AirSpeed = 25,
	AirClearance = 34,
	AirTurnMargin = 22,
})

local function readAttr(inst, name, defaultVal)
	local v = inst:GetAttribute(name)
	if v == nil then
		return defaultVal
	end
	return v
end

local function buildHabitatRecord(part)
	local radius = tonumber(readAttr(part, "HabitatRadius", 250)) or 250
	local activationDistance = math.max(50, tonumber(readAttr(part, "ActivationDistance", 600)) or 600)
	return {
		id = tostring(readAttr(part, "HabitatId", part.Name)),
		part = part,
		variantId = tostring(readAttr(part, "VariantId", "Bosque")),
		maxPopulation = math.max(0, math.floor(tonumber(readAttr(part, "MaxPopulation", 2)) or 2)),
		habitatRadius = math.max(20, radius),
		activationDistance = activationDistance,
		deactivationDistance = math.max(activationDistance + 1, tonumber(readAttr(part, "DeactivationDistance", 900)) or 900),
		airTurnMargin = math.clamp(tonumber(readAttr(part, "AirTurnMargin", HabitatService.BEHAVIOR.AirTurnMargin)) or 22, 0, 50),
		flightChance = math.clamp(tonumber(readAttr(part, "FlightChance", HabitatService.BEHAVIOR.FlightChance)) or 0.30, 0, 1),
		despawnGraceSeconds = math.max(1, tonumber(readAttr(part, "DespawnGraceSeconds", 30)) or 30),
		temperament = tostring(readAttr(part, "Temperament", "Passive")),
		allowFlight = (readAttr(part, "AllowFlight", false) == true),
		enabled = (readAttr(part, "Enabled", true) ~= false),
	}
end

function HabitatService.new()
	local self = setmetatable({}, HabitatService)
	self.habitatsById = {}
	self.habitatsByPart = {}
	self.conns = {}
	self.rng = Random.new()

	local folder = Workspace:FindFirstChild("DragonHabitats")
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "DragonHabitats"
		folder.Parent = Workspace
	end
	self.folder = folder

	local function registerPart(part)
		if not part or not part:IsA("BasePart") then return end
		if not part:IsDescendantOf(Workspace) or self.habitatsByPart[part] then return end
		local rec = buildHabitatRecord(part)
		if self.habitatsById[rec.id] then
			warn("[WyvernV048] Duplicate habitat id:", rec.id, part:GetFullName())
			return
		end
		self.habitatsByPart[part] = rec
		self.habitatsById[rec.id] = rec
		if not CollectionService:HasTag(part, HabitatService.TAG_NAME) then
			CollectionService:AddTag(part, HabitatService.TAG_NAME)
		end
	end

	local function unregisterPart(part)
		local rec = self.habitatsByPart[part]
		if not rec then return end
		self.habitatsByPart[part] = nil
		if self.habitatsById[rec.id] == rec then
			self.habitatsById[rec.id] = nil
		end
	end

	for _, ch in ipairs(folder:GetChildren()) do
		registerPart(ch)
	end
	for _, tagged in ipairs(CollectionService:GetTagged(HabitatService.TAG_NAME)) do
		registerPart(tagged)
	end

	table.insert(self.conns, folder.ChildAdded:Connect(registerPart))
	table.insert(self.conns, folder.ChildRemoved:Connect(unregisterPart))
	table.insert(self.conns, CollectionService:GetInstanceAddedSignal(HabitatService.TAG_NAME):Connect(registerPart))
	table.insert(self.conns, CollectionService:GetInstanceRemovedSignal(HabitatService.TAG_NAME):Connect(unregisterPart))

	return self
end

function HabitatService:RefreshAttributes(rec)
	if not rec or not rec.part or not rec.part.Parent then return rec end
	local updated = buildHabitatRecord(rec.part)
	updated.id = rec.id -- Runtime identity remains stable until re-registration.
	for k, v in pairs(updated) do
		rec[k] = v
	end
	return rec
end

function HabitatService:GetAll()
	local list = {}
	for _, rec in pairs(self.habitatsByPart) do
		if rec.part and rec.part.Parent then
			self:RefreshAttributes(rec)
			table.insert(list, rec)
		end
	end
	return list
end

function HabitatService:GetById(habitatId)
	local rec = self.habitatsById[habitatId]
	if rec and rec.part and rec.part.Parent then
		return rec
	end
	return nil
end

-- Mide la distancia desde worldPos hasta el volumen de la region del habitat (0 si esta dentro).
function HabitatService:GetRegionDistance(rec, worldPos)
	local part = rec and rec.part
	if not part or not part.Parent then
		return math.huge
	end
	local localPos = part.CFrame:PointToObjectSpace(worldPos)
	local half = part.Size * 0.5
	local dx = math.max(0, math.abs(localPos.X) - half.X)
	local dy = math.max(0, math.abs(localPos.Y) - half.Y)
	local dz = math.max(0, math.abs(localPos.Z) - half.Z)
	return math.sqrt(dx * dx + dy * dy + dz * dz)
end

function HabitatService:GetHorizontalCenterDistance(rec, worldPos)
	local part = rec and rec.part
	if not part or not part.Parent then
		return math.huge
	end
	local delta = Vector3.new(worldPos.X - part.Position.X, 0, worldPos.Z - part.Position.Z)
	return delta.Magnitude
end

function HabitatService:IsPointInTerritory(rec, worldPos, margin)
	if not rec or not rec.part or not rec.part.Parent then
		return false
	end
	local m = margin or 0
	return self:GetHorizontalCenterDistance(rec, worldPos) <= math.max(10, rec.habitatRadius - m)
end

function HabitatService:GetRandomPointInTerritory(rec, minFrac, maxFrac)
	local part = rec.part
	local fMin = minFrac or 0.15
	local fMax = maxFrac or 0.85
	local angle = self.rng:NextNumber(0, math.pi * 2)
	local r = rec.habitatRadius * math.sqrt(self.rng:NextNumber(fMin * fMin, fMax * fMax))
	return Vector3.new(
		part.Position.X + math.cos(angle) * r,
		part.Position.Y + part.Size.Y * 0.5 + 40,
		part.Position.Z + math.sin(angle) * r
	)
end

function HabitatService:Destroy()
	for _, c in ipairs(self.conns) do
		if c and c.Connected then c:Disconnect() end
	end
	table.clear(self.conns)
	table.clear(self.habitatsById)
	table.clear(self.habitatsByPart)
end

return HabitatService
