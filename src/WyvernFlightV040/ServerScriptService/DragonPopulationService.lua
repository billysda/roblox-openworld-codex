-- DragonPopulationService.lua
-- V047: Administrador central de poblacion salvaje (sin bucles por dragon).
-- Comprueba proximidad cada 2 segundos, genera con raycast/espacio seguro y despawnea tras gracia.

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local wyvV040 = ReplicatedStorage:WaitForChild("WyvernV040")
local DragonProfiles = require(wyvV040:WaitForChild("Config"):WaitForChild("DragonProfiles"))
local DragonAttributes = require(wyvV040:WaitForChild("Shared"):WaitForChild("DragonAttributes"))

local DragonPopulationService = {}
DragonPopulationService.__index = DragonPopulationService

DragonPopulationService.CHECK_INTERVAL_SEC = 2.0
DragonPopulationService.GLOBAL_WILD_CAP = 8

local function collectPlayerPositions()
	local list = {}
	for _, plr in ipairs(Players:GetPlayers()) do
		local ch = plr.Character
		local root = ch and ch:FindFirstChild("HumanoidRootPart")
		local hum = ch and ch:FindFirstChildOfClass("Humanoid")
		if root and hum and hum.Health > 0 then
			table.insert(list, {
				player = plr,
				pos = root.Position,
				look = root.CFrame.LookVector,
			})
		end
	end
	return list
end

function DragonPopulationService.new(habitatService)
	local self = setmetatable({}, DragonPopulationService)
	self.habitatService = habitatService
	self.rng = Random.new()
	self.nextCheckAt = 0

	-- Datos ligeros por habitat (sobreviven cuando el habitat esta inactivo)
	self.habitatMeta = {}
	-- Entidades salvajes activas: [entityId] = { model, habitatId, variantId, spawnTime }
	self.activeWild = {}
	self.activeCount = 0

	return self
end

function DragonPopulationService:_getMeta(habitatId)
	local meta = self.habitatMeta[habitatId]
	if not meta then
		meta = {
			inactiveSince = nil,
			totalSpawned = 0,
			totalDespawned = 0,
			activeIds = {},
		}
		self.habitatMeta[habitatId] = meta
	end
	return meta
end

function DragonPopulationService:_countHabitatActive(habitatId)
	local meta = self:_getMeta(habitatId)
	local count = 0
	for id, entry in pairs(meta.activeIds) do
		if entry.model and entry.model.Parent then
			count += 1
		else
			meta.activeIds[id] = nil
			if self.activeWild[id] then
				self.activeWild[id] = nil
				self.activeCount = math.max(0, self.activeCount - 1)
			end
		end
	end
	return count
end

function DragonPopulationService:_findSafeSpawnCFrame(habitat, playerInfos)
	local cfg = DragonProfiles.GetConfigForVariant(habitat.variantId)
	local cSize = cfg.ColliderSize or Vector3.new(5.6, 2.8, 8.4)
	local hipH = cfg.GroundHipHeight or 2.5

	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	local excludes = {}
	if habitat.part then table.insert(excludes, habitat.part) end
	local habFolder = Workspace:FindFirstChild("DragonHabitats")
	if habFolder then table.insert(excludes, habFolder) end
	rayParams.FilterDescendantsInstances = excludes

	local overlapParams = OverlapParams.new()
	overlapParams.FilterType = Enum.RaycastFilterType.Exclude
	overlapParams.FilterDescendantsInstances = excludes

	local bestCF = nil
	local bestScore = -math.huge

	for _ = 1, 14 do
		local probe = self.habitatService:GetRandomPointInTerritory(habitat, 0.15, 0.80)
		local res = Workspace:Raycast(probe, Vector3.new(0, -160, 0), rayParams)
		if res and res.Normal.Y >= 0.88 then
			local groundPos = res.Position
			local spawnPos = groundPos + Vector3.new(0, hipH + 1.1, 0)
			local boxCF = CFrame.new(spawnPos + Vector3.new(0, cSize.Y * 0.35, 0))
			local boxSize = cSize + Vector3.new(2.0, 0.5, 2.0)

			local blocked = false
			for _, hit in ipairs(Workspace:GetPartBoundsInBox(boxCF, boxSize, overlapParams)) do
				if hit ~= res.Instance and hit.CanCollide then
					blocked = true
					break
				end
			end

			if not blocked then
				-- Verificar distancia minima respecto a otros dragones activos
				for _, wild in pairs(self.activeWild) do
					if wild.model and wild.model.PrimaryPart then
						if (wild.model.PrimaryPart.Position - spawnPos).Magnitude < 22.0 then
							blocked = true
							break
						end
					end
				end
			end

			if not blocked then
				-- Preferir puntos alejados u ocultos respecto a jugadores cercanos
				local score = 0
				for _, pInfo in ipairs(playerInfos) do
					local toSpawn = spawnPos - pInfo.pos
					local dist = toSpawn.Magnitude
					if dist < 45 then
						score -= 200
					elseif dist < 95 then
						score -= 40
					else
						score += math.min(dist, 220) * 0.25
					end
					if dist > 1e-3 and pInfo.look:Dot(toSpawn.Unit) > 0.55 and dist < 160 then
						score -= 90
					end
				end

				if score > bestScore then
					bestScore = score
					local yaw = self.rng:NextNumber(0, math.pi * 2)
					bestCF = CFrame.new(spawnPos) * CFrame.fromEulerAnglesYXZ(0, yaw, 0)
				end
			end
		end
	end

	return bestCF
end

function DragonPopulationService:_spawnOne(habitat, playerInfos)
	if self.activeCount >= DragonPopulationService.GLOBAL_WILD_CAP then
		return false
	end
	if habitat.variantId == "Agua" then
		return false
	end

	local spawnCF = self:_findSafeSpawnCFrame(habitat, playerInfos)
	if not spawnCF then
		return false
	end

	local entityId = string.format("%s_%s", habitat.variantId, HttpService:GenerateGUID(false):sub(1, 8))
	local model = DragonProfiles.CreatePhysicalEntity(habitat.variantId, spawnCF, {
		entityId = entityId,
		modelName = string.format("Wild_%s_%s", habitat.id, entityId:sub(-4)),
		authorityMode = "Server",
		ownershipState = "Wild",
		controlState = "Autonomous",
		ownerUserId = 0,
		habitatId = habitat.id,
		temperament = habitat.temperament,
		allowFlight = habitat.allowFlight,
	})
	model.Parent = Workspace

	local meta = self:_getMeta(habitat.id)
	local entry = {
		entityId = entityId,
		habitatId = habitat.id,
		variantId = habitat.variantId,
		model = model,
		spawnTime = os.clock(),
	}
	meta.activeIds[entityId] = entry
	meta.totalSpawned += 1
	self.activeWild[entityId] = entry
	self.activeCount += 1
	return true
end

function DragonPopulationService:_despawnEntry(entry)
	if not entry then return end
	local meta = self:_getMeta(entry.habitatId)
	local m = entry.model
	if m and m.Parent then
		-- Seguridad: nunca retirar dragones montados, domesticados o sin HabitatId
		if m:GetAttribute(DragonAttributes.OwnershipState) ~= "Wild" then return end
		if tostring(m:GetAttribute(DragonAttributes.HabitatId) or "") == "" then return end
		if m:GetAttribute(DragonAttributes.ControlState) == "Mounted" then return end
		local dtRoot = m:FindFirstChild("DT_Root")
		if dtRoot and dtRoot:GetAttribute(DragonAttributes.MountState) == "MOUNTED" then return end

		m:Destroy()
		meta.totalDespawned += 1
	end
	meta.activeIds[entry.entityId] = nil
	if self.activeWild[entry.entityId] then
		self.activeWild[entry.entityId] = nil
		self.activeCount -= 1
	end
end

function DragonPopulationService:DespawnHabitat(habitatId, playerInfos)
	local meta = self:_getMeta(habitatId)
	local toRemove = {}
	for _, entry in pairs(meta.activeIds) do
		table.insert(toRemove, entry)
	end
	for _, entry in ipairs(toRemove) do
		local root = entry.model and entry.model.PrimaryPart
		local nearby = false
		for _, playerInfo in ipairs(playerInfos or {}) do
			if root and (root.Position - playerInfo.pos).Magnitude <= 80 then
				nearby = true
				break
			end
		end
		if not nearby then self:_despawnEntry(entry) end
	end
end

function DragonPopulationService:Step(now)
	if now < self.nextCheckAt then
		return
	end
	self.nextCheckAt = now + DragonPopulationService.CHECK_INTERVAL_SEC

	local playerInfos = collectPlayerPositions()
	for habitatId, meta in pairs(self.habitatMeta) do
		if not self.habitatService:GetById(habitatId) then
			self:DespawnHabitat(habitatId, playerInfos)
			if next(meta.activeIds) == nil then self.habitatMeta[habitatId] = nil end
		end
	end
	for _, habitat in ipairs(self.habitatService:GetAll()) do
		local meta = self:_getMeta(habitat.id)
		local currentPop = self:_countHabitatActive(habitat.id)

		if not habitat.enabled then
			if currentPop > 0 then
				self:DespawnHabitat(habitat.id, playerInfos)
			end
			continue
		end

		local minDist = math.huge
		for _, pInfo in ipairs(playerInfos) do
			local d = self.habitatService:GetRegionDistance(habitat, pInfo.pos)
			if d < minDist then
				minDist = d
			end
		end

		if minDist <= habitat.activationDistance then
			meta.inactiveSince = nil
			if currentPop < habitat.maxPopulation and self.activeCount < DragonPopulationService.GLOBAL_WILD_CAP then
				self:_spawnOne(habitat, playerInfos)
			end
		elseif minDist > habitat.deactivationDistance then
			if currentPop > 0 then
				if not meta.inactiveSince then
					meta.inactiveSince = now
				elseif (now - meta.inactiveSince) >= habitat.despawnGraceSeconds then
					self:DespawnHabitat(habitat.id, playerInfos)
					meta.inactiveSince = nil
				end
			else
				meta.inactiveSince = nil
			end
		else
			-- En banda de histeresis (activation..deactivation): mantener poblacion actual
			meta.inactiveSince = nil
		end
	end
end

function DragonPopulationService:GetSummary()
	return {
		activeCount = self.activeCount,
		globalCap = DragonPopulationService.GLOBAL_WILD_CAP,
		habitats = self.habitatMeta,
	}
end

function DragonPopulationService:Destroy()
	local all = {}
	for _, entry in pairs(self.activeWild) do
		table.insert(all, entry)
	end
	for _, entry in ipairs(all) do
		self:_despawnEntry(entry)
	end
	table.clear(self.activeWild)
	table.clear(self.habitatMeta)
	self.activeCount = 0
end

return DragonPopulationService
