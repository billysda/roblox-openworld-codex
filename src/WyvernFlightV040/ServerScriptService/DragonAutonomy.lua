-- DragonAutonomy.lua
-- V047: Maquina de estados salvaje compartida (2 Hz distribuidos por entidad, sin bucles por dragon).
-- Estados: WILD_IDLE | WILD_WANDER | WILD_OBSERVE | WILD_RETURN | WILD_WAIT

local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local wyvV040 = ReplicatedStorage:WaitForChild("WyvernV040")
local DragonAttributes = require(wyvV040:WaitForChild("Shared"):WaitForChild("DragonAttributes"))
local GroundLocomotion = require(wyvV040:WaitForChild("Shared"):WaitForChild("Motion"):WaitForChild("GroundLocomotion"))

local DragonAutonomy = {}
DragonAutonomy.__index = DragonAutonomy

local THINK_INTERVAL = 0.5 -- ~2 Hz por entidad
local OBSERVE_ENTER_DIST = 45.0
local OBSERVE_EXIT_DIST = 56.0
local PATH_COOLDOWN_SEC = 4.0
local MAX_PATH_RETRIES = 2
local WAYPOINT_REACH_DIST = 10.0

local function horizontal(v)
	return Vector3.new(v.X, 0, v.Z)
end

local function normalizeAngleRad(a)
	while a > math.pi do a -= 2 * math.pi end
	while a < -math.pi do a += 2 * math.pi end
	return a
end

local function computeTurnInput(currentYaw, targetDirXZ)
	if targetDirXZ.Magnitude < 1e-3 then
		return 0
	end
	local desiredYaw = math.atan2(-targetDirXZ.X, -targetDirXZ.Z)
	local err = normalizeAngleRad(desiredYaw - currentYaw)
	if math.abs(err) < math.rad(6) then
		return 0
	end
	return math.clamp(-err / math.rad(35), -1, 1)
end

local function findNearestPlayer(pos, maxDist)
	local bestPlr, bestPos, bestDist = nil, nil, maxDist
	for _, plr in ipairs(Players:GetPlayers()) do
		local ch = plr.Character
		local hum = ch and ch:FindFirstChildOfClass("Humanoid")
		local root = ch and ch:FindFirstChild("HumanoidRootPart")
		if ch and hum and hum.Health > 0 and root then
			local d = (root.Position - pos).Magnitude
			if d < bestDist then
				bestDist = d
				bestPlr = plr
				bestPos = root.Position
			end
		end
	end
	return bestPlr, bestPos, bestDist
end

function DragonAutonomy.new(habitatService)
	local self = setmetatable({}, DragonAutonomy)
	self.habitatService = habitatService
	self.agents = {}
	self.rng = Random.new()
	self.cursor = 0
	return self
end

function DragonAutonomy:Register(record)
	if not record or self.agents[record] then return end
	local now = os.clock()
	local jitter = self.rng:NextNumber(0, THINK_INTERVAL)
	local agent = {
		record = record,
		state = "WILD_IDLE",
		stateUntil = now + self.rng:NextNumber(3.0, 6.0),
		nextThinkAt = now + jitter,
		targetPos = nil,
		waypoints = nil,
		waypointIdx = 1,
		lastPathTime = -100,
		pathRetries = 0,
		lastProgressPos = record.hrp.Position,
		stalledSec = 0,
		observeCooldownUntil = 0,
	}
	self.agents[record] = agent
	self:_syncAttributes(agent, 0)
end

function DragonAutonomy:Unregister(record)
	if record then
		self.agents[record] = nil
	end
end

function DragonAutonomy:_syncAttributes(agent, observeUserId)
	local rec = agent.record
	if rec.wyvern and rec.wyvern.Parent then
		rec.wyvern:SetAttribute(DragonAttributes.BehaviorState, agent.state)
	end
	if rec.dtRoot and rec.dtRoot.Parent then
		rec.dtRoot:SetAttribute(DragonAttributes.BehaviorState, agent.state)
		if observeUserId ~= nil then
			rec.dtRoot:SetAttribute(DragonAttributes.ObserveTargetUserId, observeUserId)
		end
	end
end

function DragonAutonomy:_setState(agent, newState, durationSec, observeUserId)
	local now = os.clock()
	agent.state = newState
	agent.stateUntil = now + (durationSec or 4.0)
	if newState ~= "WILD_WANDER" and newState ~= "WILD_RETURN" then
		agent.waypoints = nil
		agent.targetPos = nil
	end
	agent.stalledSec = 0
	agent.lastProgressPos = agent.record.hrp.Position
	self:_syncAttributes(agent, observeUserId or 0)
end

function DragonAutonomy:_hasClearDirectLine(rec, fromPos, toPos)
	local delta = horizontal(toPos - fromPos)
	local dist = delta.Magnitude
	if dist < 2.0 then return true end

	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	rayParams.FilterDescendantsInstances = { rec.wyvern }
	local origin = fromPos + Vector3.new(0, 1.5, 0)
	local res = Workspace:Raycast(origin, delta.Unit * math.min(dist, 45.0), rayParams)
	return res == nil
end

function DragonAutonomy:_computePath(agent, goalPos)
	local now = os.clock()
	if now - agent.lastPathTime < PATH_COOLDOWN_SEC then
		return false
	end
	if agent.pathRetries >= MAX_PATH_RETRIES then
		return false
	end

	agent.lastPathTime = now
	agent.pathRetries += 1
	local rec = agent.record
	local cSize = rec.cfg.ColliderSize or Vector3.new(5.6, 2.8, 8.4)
	local radius = math.max(3.0, math.max(cSize.X, cSize.Z) * 0.5)

	local path = PathfindingService:CreatePath({
		AgentRadius = radius,
		AgentHeight = math.max(4.0, cSize.Y + 2.0),
		AgentCanJump = false,
		AgentCanClimb = false,
		WaypointSpacing = 12,
	})
	local ok = pcall(function()
		path:ComputeAsync(rec.hrp.Position, goalPos)
	end)
	if ok and path.Status == Enum.PathStatus.Success then
		local wps = path:GetWaypoints()
		if #wps >= 2 then
			agent.waypoints = wps
			agent.waypointIdx = 2
			return true
		end
	end
	return false
end

function DragonAutonomy:_pickGroundGoal(habitat, rec, minFrac, maxFrac)
	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	local excludes = { rec.wyvern }
	if habitat.part then
		table.insert(excludes, habitat.part)
	end
	rayParams.FilterDescendantsInstances = excludes

	for _ = 1, 6 do
		local probe = self.habitatService:GetRandomPointInTerritory(habitat, minFrac, maxFrac)
		local res = Workspace:Raycast(probe, Vector3.new(0, -140, 0), rayParams)
		if res and res.Normal.Y >= 0.85 then
			return res.Position + Vector3.new(0, (rec.cfg.GroundHipHeight or 2.5) + 1.0, 0)
		end
	end
	return nil
end

function DragonAutonomy:_steerTowards(agent, goalPos, walkForward)
	local rec = agent.record
	local hrp = rec.hrp
	local si = rec.serverInputs
	local curYaw = GroundLocomotion.headingFromCFrame(hrp.CFrame)

	local activeGoal = goalPos
	if agent.waypoints and agent.waypointIdx <= #agent.waypoints then
		activeGoal = agent.waypoints[agent.waypointIdx].Position
		if horizontal(activeGoal - hrp.Position).Magnitude < WAYPOINT_REACH_DIST then
			agent.waypointIdx += 1
			if agent.waypointIdx <= #agent.waypoints then
				activeGoal = agent.waypoints[agent.waypointIdx].Position
			else
				agent.waypoints = nil
				activeGoal = goalPos
			end
		end
	end

	local dirXZ = horizontal(activeGoal - hrp.Position)
	local turn = computeTurnInput(curYaw, dirXZ)
	si.forward = (math.abs(turn) > 0.75) and (walkForward * 0.45) or walkForward
	si.turn = turn
	si.vertical = 0
	si.boost = false
end

function DragonAutonomy:_stepAgent(agent, now, dtEstimate)
	local rec = agent.record
	local wyvern = rec.wyvern
	local dtRoot = rec.dtRoot
	local si = rec.serverInputs

	-- Bloqueo estricto: nunca actuar si esta montado o no es Wild/Autonomous
	if rec.mountAuth:IsMounted()
		or wyvern:GetAttribute(DragonAttributes.OwnershipState) ~= "Wild"
		or wyvern:GetAttribute(DragonAttributes.ControlState) ~= "Autonomous" then
		si.forward = 0
		si.turn = 0
		si.vertical = 0
		si.boost = false
		return
	end

	local habitatId = wyvern:GetAttribute(DragonAttributes.HabitatId)
	local habitat = habitatId and self.habitatService:GetById(habitatId) or nil
	local pos = rec.hrp.Position

	-- 1. Prioridad territorial: regresar si sale del radio del habitat
	if habitat and not self.habitatService:IsPointInTerritory(habitat, pos, 0) then
		if agent.state ~= "WILD_RETURN" then
			local returnGoal = self:_pickGroundGoal(habitat, rec, 0.05, 0.45) or habitat.part.Position
			agent.targetPos = returnGoal
			agent.pathRetries = 0
			self:_setState(agent, "WILD_RETURN", 14.0, 0)
		end
	end

	-- 2. Deteccion pasiva de jugador cercano -> WILD_OBSERVE (usa HeadIK existente, nunca ataca/persigue)
	local nearPlr, nearPos, nearDist = findNearestPlayer(pos, OBSERVE_EXIT_DIST)
	if agent.state ~= "WILD_RETURN" and agent.state ~= "WILD_WAIT" then
		if nearPlr and nearDist <= OBSERVE_ENTER_DIST and now >= agent.observeCooldownUntil then
			if agent.state ~= "WILD_OBSERVE" then
				self:_setState(agent, "WILD_OBSERVE", self.rng:NextNumber(4.5, 8.0), nearPlr.UserId)
			else
				self:_syncAttributes(agent, nearPlr.UserId)
			end
		elseif agent.state == "WILD_OBSERVE" and (not nearPlr or nearDist > OBSERVE_EXIT_DIST or now >= agent.stateUntil) then
			agent.observeCooldownUntil = now + 4.0
			self:_setState(agent, "WILD_IDLE", self.rng:NextNumber(3.0, 5.0), 0)
		end
	end

	-- 3. Ejecucion por estado
	if agent.state == "WILD_IDLE" then
		si.forward = 0
		si.turn = 0
		si.vertical = 0
		si.boost = false
		if now >= agent.stateUntil then
			if habitat then
				local goal = self:_pickGroundGoal(habitat, rec, 0.15, 0.85)
				if goal then
					agent.targetPos = goal
					agent.pathRetries = 0
					agent.waypoints = nil
					self:_setState(agent, "WILD_WANDER", self.rng:NextNumber(8.0, 14.0), 0)
					if not self:_hasClearDirectLine(rec, pos, goal) then
						self:_computePath(agent, goal)
					end
					return
				end
			end
			agent.stateUntil = now + self.rng:NextNumber(3.0, 6.0)
		end

	elseif agent.state == "WILD_OBSERVE" then
		si.forward = 0
		si.vertical = 0
		si.boost = false
		if nearPos then
			local curYaw = GroundLocomotion.headingFromCFrame(rec.hrp.CFrame)
			local dirXZ = horizontal(nearPos - pos)
			local desiredYaw = dirXZ.Magnitude > 1e-3 and math.atan2(-dirXZ.X, -dirXZ.Z) or curYaw
			local err = math.abs(normalizeAngleRad(desiredYaw - curYaw))
			-- Girar cuerpo suavemente solo si el jugador esta muy de lado (> 48 deg); HeadIK hace el resto
			si.turn = (err > math.rad(48)) and computeTurnInput(curYaw, dirXZ) * 0.6 or 0
		else
			si.turn = 0
		end

	elseif agent.state == "WILD_WANDER" or agent.state == "WILD_RETURN" then
		local goal = agent.targetPos
		if not goal then
			self:_setState(agent, "WILD_IDLE", self.rng:NextNumber(3.0, 5.0), 0)
			return
		end

		local distGoal = horizontal(goal - pos).Magnitude
		if distGoal <= WAYPOINT_REACH_DIST or (agent.state == "WILD_RETURN" and habitat and self.habitatService:IsPointInTerritory(habitat, pos, habitat.habitatRadius * 0.22)) then
			si.forward = 0
			si.turn = 0
			self:_setState(agent, "WILD_IDLE", self.rng:NextNumber(4.0, 7.5), 0)
			return
		end

		local moved = horizontal(pos - agent.lastProgressPos).Magnitude
		if moved < 1.0 then
			agent.stalledSec += dtEstimate
		else
			agent.stalledSec = 0
			agent.lastProgressPos = pos
		end

		if agent.stalledSec >= 1.5 then
			if not agent.waypoints and self:_computePath(agent, goal) then
				agent.stalledSec = 0
			else
				si.forward = 0
				si.turn = 0
				self:_setState(agent, "WILD_WAIT", self.rng:NextNumber(2.0, 3.5), 0)
				return
			end
		elseif now >= agent.stateUntil then
			si.forward = 0
			si.turn = 0
			self:_setState(agent, "WILD_IDLE", self.rng:NextNumber(3.5, 6.5), 0)
			return
		end

		self:_steerTowards(agent, goal, agent.state == "WILD_RETURN" and 0.50 or 0.40)

	elseif agent.state == "WILD_WAIT" then
		si.forward = 0
		si.turn = 0
		si.vertical = 0
		si.boost = false
		if now >= agent.stateUntil then
			self:_setState(agent, "WILD_IDLE", self.rng:NextNumber(2.5, 4.5), 0)
		end
	end
end

-- Paso centralizado y distribuido (~2 Hz por entidad, maximo N evaluaciones por frame).
function DragonAutonomy:Step(maxPerFrame)
	local now = os.clock()
	local budget = maxPerFrame or 2
	local stepped = 0
	for _, agent in pairs(self.agents) do
		if now >= agent.nextThinkAt then
			local dtEst = math.max(THINK_INTERVAL, now - (agent.nextThinkAt - THINK_INTERVAL))
			agent.nextThinkAt = now + THINK_INTERVAL
			self:_stepAgent(agent, now, dtEst)
			stepped += 1
			if stepped >= budget then
				break
			end
		end
	end
end

function DragonAutonomy:Destroy()
	table.clear(self.agents)
end

return DragonAutonomy
