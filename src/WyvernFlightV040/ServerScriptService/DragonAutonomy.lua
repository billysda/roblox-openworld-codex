-- DragonAutonomy.lua
-- V048: Decisiones escalonadas e intenciones para el motor fisico compartido.

local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local wyvV040 = ReplicatedStorage:WaitForChild("WyvernV040")
local DragonAttributes = require(wyvV040:WaitForChild("Shared"):WaitForChild("DragonAttributes"))
local HabitatService = require(script.Parent.HabitatService)
local WildAirNavigation = require(script.Parent.WildAirNavigation)
local BEHAVIOR = HabitatService.BEHAVIOR
local STOP = table.freeze({ mode = "Hover" })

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
	self.order = {}
	self.cursor = 0
	self.pendingPaths = 0
	return self
end

function DragonAutonomy:Register(record)
	if not record or self.agents[record] then return end
	local now = os.clock()
	local jitter = self.rng:NextNumber(0, THINK_INTERVAL)
	local habitat = self.habitatService:GetById(record.wyvern:GetAttribute(DragonAttributes.HabitatId))
	local agent = {
		record = record,
		state = "WILD_IDLE",
		stateUntil = now + self.rng:NextNumber(BEHAVIOR.Idle.Min, BEHAVIOR.Idle.Max),
		nextThinkAt = now + jitter,
		targetPos = nil,
		waypoints = nil,
		waypointIdx = 1,
		lastPathTime = -100,
		pathRetries = 0,
		lastProgressPos = record.hrp.Position,
		stalledSec = 0,
		observeCooldownUntil = 0,
		nextFlightAt = now,
		navigation = WildAirNavigation.new(record, self.habitatService.folder, habitat and habitat.part, BEHAVIOR),
	}
	self.agents[record] = agent
	table.insert(self.order, agent)
	self:_syncAttributes(agent, 0)
end

function DragonAutonomy:Unregister(record)
	local agent = self.agents[record]
	if not agent then return end
	local index = table.find(self.order, agent)
	table.remove(self.order, index)
	if index <= self.cursor then self.cursor -= 1 end
	self.agents[record] = nil
	record.moveIntent = nil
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
	agent.record.moveIntent = STOP
	agent.state = newState
	agent.stateUntil = now + (durationSec or 4.0)
	if newState ~= "WILD_WANDER" and newState ~= "WILD_RETURN" then
		agent.waypoints = nil
		agent.targetPos = nil
	end
	if newState ~= "WILD_LANDING" then agent.landingGoal = nil end
	agent.stalledSec = 0
	agent.lastProgressPos = agent.record.hrp.Position
	self:_syncAttributes(agent, observeUserId or 0)
end

function DragonAutonomy:_hasClearDirectLine(agent, fromPos, toPos)
	local delta = horizontal(toPos - fromPos)
	local dist = delta.Magnitude
	if dist < 2 then return true end
	return not Workspace:Raycast(fromPos + Vector3.new(0, 1.5, 0),
		delta.Unit * math.min(dist, 45), agent.navigation.params)
end

function DragonAutonomy:_requestPath(agent, goalPos)
	if agent.pendingPath then return true end
	local now = os.clock()
	if now - agent.lastPathTime < PATH_COOLDOWN_SEC or agent.pathRetries >= MAX_PATH_RETRIES
		or self.pendingPaths >= 2 then return false end

	agent.lastPathTime = now
	agent.pathRetries += 1
	agent.pendingPath = true
	self.pendingPaths += 1
	local rec = agent.record
	local startPos = rec.hrp.Position
	local cSize = rec.cfg.ColliderSize
	task.defer(function()
		local path
		local ok, waypoints = pcall(function()
			path = PathfindingService:CreatePath({
				AgentRadius = math.max(3, math.max(cSize.X, cSize.Z) * 0.5),
				AgentHeight = math.max(4, cSize.Y + 2),
				AgentCanJump = false,
				AgentCanClimb = false,
				WaypointSpacing = 12,
			})
			path:ComputeAsync(startPos, goalPos)
			return path.Status == Enum.PathStatus.Success and path:GetWaypoints() or nil
		end)
		if path then path:Destroy() end
		self.pendingPaths -= 1
		agent.pendingPath = false
		if ok and waypoints and #waypoints >= 2 and self.agents[rec] == agent
			and agent.targetPos == goalPos and (agent.state == "WILD_WANDER" or agent.state == "WILD_RETURN") then
			agent.waypoints = waypoints
			agent.waypointIdx = 2
			agent.stalledSec = 0
		end
	end)
	return true
end

function DragonAutonomy:_pickGroundGoal(habitat, agent, minFrac, maxFrac)
	local rec = agent.record
	for _ = 1, 6 do
		local probe = self.habitatService:GetRandomPointInTerritory(habitat, minFrac, maxFrac)
		local res = Workspace:Raycast(probe, Vector3.new(0, -140, 0), agent.navigation.params)
		if res and res.Normal.Y >= 0.85 then
			return res.Position + Vector3.new(0, rec.cfg.GroundHipHeight + 1, 0)
		end
	end
	return nil
end

function DragonAutonomy:_steerTowards(agent, goalPos, speed)
	local rec = agent.record
	local hrp = rec.hrp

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

	rec.moveIntent = { direction = activeGoal - hrp.Position, speed = speed }
end

function DragonAutonomy:_idle(agent)
	self:_setState(agent, "WILD_IDLE", self.rng:NextNumber(BEHAVIOR.Idle.Min, BEHAVIOR.Idle.Max))
end

function DragonAutonomy:_stepAir(agent, habitat, now)
	local rec = agent.record
	local controller = rec.serverController
	local pos = rec.hrp.Position
	local nav = agent.navigation
	if controller.flight.isTakeoff then return end

	local center = habitat.part.Position
	local dist = horizontal(pos - center).Magnitude
	if dist > habitat.habitatRadius and agent.state ~= "WILD_RETURN" then
		self:_setState(agent, "WILD_RETURN", 15)
		agent.airGoal = nil
	elseif agent.state == "WILD_RETURN" and dist < habitat.habitatRadius * 0.73 then
		self:_setState(agent, now >= agent.airUntil and "WILD_LANDING" or "WILD_AIR_PATROL", 15)
		agent.airGoal = nil
	elseif agent.state == "WILD_TAKEOFF" then
		self:_setState(agent, "WILD_AIR_PATROL", BEHAVIOR.AirPatrol.Max)
	elseif not habitat.allowFlight and agent.state == "WILD_AIR_PATROL" then
		self:_setState(agent, "WILD_LANDING", 15)
	elseif agent.state == "WILD_AIR_PATROL" and now >= agent.airUntil and now >= (agent.retryLandAt or 0) then
		self:_setState(agent, "WILD_LANDING", 15)
	end

	if agent.state == "WILD_LANDING" then
		local intent, target = nav:Landing(habitat, agent.landingGoal)
		if intent and now < agent.stateUntil then
			agent.landingGoal = target
			rec.moveIntent = intent
			return
		end
		self:_setState(agent, "WILD_AIR_PATROL", 4)
		agent.retryLandAt = now + 4
		agent.airGoal = nil
	end

	if agent.state == "WILD_RETURN" then
		rec.moveIntent = nav:Guide(habitat, center, BEHAVIOR.AirSpeed)
	else
		if not agent.airGoal or horizontal(agent.airGoal - pos).Magnitude < 28 then
			local heading = CFrame.fromEulerAnglesYXZ(0, controller.flight.yaw, 0).LookVector
			local bearing = math.rad(agent.orbitSign * self.rng:NextNumber(26, 57))
			local direction = CFrame.fromAxisAngle(Vector3.yAxis, bearing):VectorToWorldSpace(heading)
			local candidate = pos + direction * math.min(105, habitat.habitatRadius * 0.58)
			local offset = horizontal(candidate - center)
			local radius = habitat.habitatRadius * 0.82
			agent.airGoal = offset.Magnitude > radius and center + offset.Unit * radius or candidate
		end
		local intent, blocked = nav:Guide(habitat, agent.airGoal, BEHAVIOR.AirSpeed)
		rec.moveIntent = intent
		if blocked then agent.airGoal = nil end
	end
end

function DragonAutonomy:_stepAgent(agent, now, dtEstimate)
	local rec = agent.record
	local wyvern = rec.wyvern
	if rec.mountAuth:IsMounted()
		or wyvern:GetAttribute(DragonAttributes.OwnershipState) ~= "Wild"
		or wyvern:GetAttribute(DragonAttributes.ControlState) ~= "Autonomous" then
		rec.moveIntent = nil
		return
	end

	local habitat = self.habitatService:GetById(wyvern:GetAttribute(DragonAttributes.HabitatId))
	local pos = rec.hrp.Position
	if not habitat then
		rec.moveIntent = STOP
		return
	end
	if not rec.serverController.ground.active then
		self:_stepAir(agent, habitat, now)
		return
	end
	if agent.airUntil then
		agent.airUntil = nil
		agent.airGoal = nil
		agent.nextFlightAt = now + BEHAVIOR.FlightRest
		self:_idle(agent)
	end

	-- 1. Prioridad territorial: regresar si sale del radio del habitat
	if habitat and not self.habitatService:IsPointInTerritory(habitat, pos, 0) then
		if agent.state ~= "WILD_RETURN" and agent.state ~= "WILD_WAIT" then
			local returnGoal = self:_pickGroundGoal(habitat, agent, 0.05, 0.45) or habitat.part.Position
			agent.targetPos = returnGoal
			agent.pathRetries = 0
			self:_setState(agent, "WILD_RETURN", 14.0, 0)
		end
	end

	-- 2. Deteccion pasiva de jugador cercano -> WILD_OBSERVE (usa HeadIK existente, nunca ataca/persigue)
	local nearPlr, nearPos, nearDist = findNearestPlayer(pos, OBSERVE_EXIT_DIST)
	if agent.state ~= "WILD_RETURN" and agent.state ~= "WILD_WAIT" then
		if agent.state == "WILD_OBSERVE" then
			if not nearPlr or now >= agent.stateUntil then
				agent.observeCooldownUntil = now + 15
				self:_idle(agent)
			else
				self:_syncAttributes(agent, nearPlr.UserId)
			end
		elseif nearPlr and nearDist <= OBSERVE_ENTER_DIST and now >= agent.observeCooldownUntil then
			self:_setState(agent, "WILD_OBSERVE", self.rng:NextNumber(4.5, 8), nearPlr.UserId)
		end
	end

	if agent.state == "WILD_IDLE" then
		if now < agent.stateUntil then return end
		local allowFlight = habitat.enabled and habitat.allowFlight and now >= agent.nextFlightAt
		if allowFlight and self.rng:NextNumber() < habitat.flightChance and agent.navigation:CanTakeoff() then
			agent.airUntil = now + self.rng:NextNumber(BEHAVIOR.AirPatrol.Min, BEHAVIOR.AirPatrol.Max)
			agent.orbitSign = self.rng:NextInteger(0, 1) == 0 and -1 or 1
			agent.retryLandAt = nil
			self:_setState(agent, "WILD_TAKEOFF", 2)
			rec.moveIntent = { mode = "Takeoff", speed = 10 }
			return
		end
		local goal = self:_pickGroundGoal(habitat, agent, 0.15, 0.85)
		if goal then
			agent.targetPos = goal
			agent.pathRetries = 0
			agent.waypoints = nil
			self:_setState(agent, "WILD_WANDER", self.rng:NextNumber(BEHAVIOR.Wander.Min, BEHAVIOR.Wander.Max))
			if not self:_hasClearDirectLine(agent, pos, goal) then self:_requestPath(agent, goal) end
		else
			self:_idle(agent)
		end
	elseif agent.state == "WILD_OBSERVE" then
		local direction = nearPos and horizontal(nearPos - pos)
		if direction and direction.Magnitude > 0.1
			and rec.hrp.CFrame.LookVector:Dot(direction.Unit) < math.cos(math.rad(48)) then
			rec.moveIntent = { direction = direction }
		else
			rec.moveIntent = STOP
		end

	elseif agent.state == "WILD_WANDER" or agent.state == "WILD_RETURN" then
		local goal = agent.targetPos
		if not goal then
			self:_idle(agent)
			return
		end

		local distGoal = horizontal(goal - pos).Magnitude
		if distGoal <= WAYPOINT_REACH_DIST or (agent.state == "WILD_RETURN"
			and self.habitatService:IsPointInTerritory(habitat, pos, habitat.habitatRadius * 0.22)) then
			self:_idle(agent)
			return
		end

		if now >= agent.stateUntil then
			self:_idle(agent)
			return
		end
		if agent.pendingPath then
			rec.moveIntent = STOP
			return
		end
		local moved = horizontal(pos - agent.lastProgressPos).Magnitude
		if moved < 1 then
			agent.stalledSec += dtEstimate
		else
			agent.stalledSec = 0
			agent.lastProgressPos = pos
		end
		if agent.stalledSec >= 2 then
			if not agent.waypoints and self:_requestPath(agent, goal) then
				rec.moveIntent = STOP
			else
				self:_setState(agent, "WILD_WAIT", self.rng:NextNumber(2, 3.5))
			end
			return
		end
		self:_steerTowards(agent, goal, rec.cfg.GroundWalkSpeed)

	elseif agent.state == "WILD_WAIT" and now >= agent.stateUntil then
		self:_idle(agent)
	end
end

-- Paso centralizado y distribuido (~2 Hz por entidad, maximo N evaluaciones por frame).
function DragonAutonomy:Step(maxPerFrame)
	local now = os.clock()
	local budget = maxPerFrame or 2
	local stepped = 0
	local count = #self.order
	for _ = 1, count do
		self.cursor = self.cursor % count + 1
		local agent = self.order[self.cursor]
		if now >= agent.nextThinkAt then
			local dtEst = math.max(THINK_INTERVAL, now - (agent.nextThinkAt - THINK_INTERVAL))
			agent.nextThinkAt = now + THINK_INTERVAL
			debug.profilebegin("WyvernV048.WildDecision")
			self:_stepAgent(agent, now, dtEst)
			debug.profileend()
			stepped += 1
			if stepped >= budget then break end
		end
	end
end

function DragonAutonomy:Destroy()
	for record in pairs(self.agents) do record.moveIntent = nil end
	table.clear(self.order)
	table.clear(self.agents)
	self.cursor = 0
end

return DragonAutonomy
