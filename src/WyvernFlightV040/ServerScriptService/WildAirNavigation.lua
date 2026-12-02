-- Local navigation for server-owned wild dragons. Every query has bounded range.
local Workspace = game:GetService("Workspace")

local WildAirNavigation = {}
WildAirNavigation.__index = WildAirNavigation

local TURN_OFFSETS = { 0, 32, -32, 65, -65, 100, -100 }
local LAND_OFFSETS = { 0, 45, -45, 90, -90, 180 }
local UP = Vector3.yAxis

local function flat(v)
	return Vector3.new(v.X, 0, v.Z)
end

local function rotate(heading, degrees)
	return CFrame.fromAxisAngle(UP, math.rad(degrees)):VectorToWorldSpace(heading)
end

function WildAirNavigation.new(record, habitatFolder, habitatPart, behavior)
	local size = record.cfg.ColliderSize
	local params = RaycastParams.new()
	params.FilterDescendantsInstances = { record.wyvern, habitatFolder, habitatPart or habitatFolder }
	params.RespectCanCollide = true
	params.IgnoreWater = true
	local overlap = OverlapParams.new()
	overlap.FilterDescendantsInstances = params.FilterDescendantsInstances
	overlap.RespectCanCollide = true
	overlap.MaxParts = 1
	return setmetatable({
		record = record,
		params = params,
		overlap = overlap,
		behavior = behavior,
		width = math.max(size.X, size.Z) + 2,
		height = size.Y + 1,
	}, WildAirNavigation)
end

function WildAirNavigation:_blocked(pos, delta)
	if delta.Magnitude < 0.1 then return false end
	local size = Vector3.new(self.width, self.height, self.width)
	return Workspace:Blockcast(CFrame.new(pos), size, delta, self.params) ~= nil
end

function WildAirNavigation:CanTakeoff()
	local rec = self.record
	if rec.dragonHum.FloorMaterial == Enum.Material.Air then return false end
	local height = rec.cfg.TakeoffDuration * rec.cfg.TakeoffVerticalSpeed + 12
	local pos = rec.hrp.Position
	local heading = flat(rec.hrp.CFrame.LookVector).Unit
	-- Cast the vertical column and the actual initial forward/climb envelope.
	return not self:_blocked(pos, UP * height)
		and not self:_blocked(pos, UP * height + heading * 12)
end

function WildAirNavigation:_clearanceTarget(origin, ahead)
	local height = self.behavior.AirClearance
	local under = Workspace:Raycast(origin + UP * 12, -UP * 105, self.params)
	local nextSurface = Workspace:Raycast(ahead + UP * 16, -UP * 110, self.params)
	if not under and not nextSurface then return origin.Y end
	return math.max(under and under.Position.Y or -math.huge, nextSurface and nextSurface.Position.Y or -math.huge) + height
end

function WildAirNavigation:Guide(habitat, goal, speed, holdAltitude)
	local rec = self.record
	local pos = rec.hrp.Position
	local modelHeading = CFrame.fromEulerAnglesYXZ(0, rec.serverController.flight.yaw, 0).LookVector
	local toGoal = flat(goal - pos)
	local direction = toGoal.Magnitude > 0.1 and toGoal.Unit or modelHeading
	local velocity = flat(rec.hrp.AssemblyLinearVelocity)
	local lookahead = math.clamp(velocity.Magnitude * 0.9 + self.width, 17, 42)
	local centerDist = flat(pos - habitat.part.Position).Magnitude
	local territoryLimit = habitat.habitatRadius + habitat.airTurnMargin
	local braking = velocity.Magnitude > 3 and self:_blocked(pos, velocity.Unit * lookahead)
	for _, angle in TURN_OFFSETS do
		local candidate = rotate(direction, angle)
		local ahead = pos + candidate * lookahead
		local aheadDist = flat(ahead - habitat.part.Position).Magnitude
		if (aheadDist <= territoryLimit or aheadDist < centerDist) and not self:_blocked(pos, ahead - pos) then
			local targetY = holdAltitude and math.max(pos.Y, goal.Y) or self:_clearanceTarget(pos, ahead)
			local climb = math.clamp((targetY - pos.Y) / 32, -0.22, 0.56)
			if climb > 0 and self:_blocked(pos, UP * 13) then climb = 0 end
			if climb < 0 and self:_blocked(pos, -UP * 10) then climb = 0.18 end
			return { direction = candidate, speed = braking and 0 or speed, climb = climb }
		end
	end
	-- Brake before changing course when no local corridor can be certified.
	local rise = not self:_blocked(pos, UP * 16)
	return { direction = direction, speed = 0, climb = rise and 0.3 or 0 }, true
end

function WildAirNavigation:_landingSurface(column)
	local rec = self.record
	local down = -UP * 95
	local center = Workspace:Raycast(column, down, self.params)
	local minNormal = math.cos(math.rad(math.min(rec.cfg.LandingMaxSlopeDeg, 25)))
	if not center or center.Normal.Y < minNormal then return nil end
	if center.Instance:IsA("BasePart") and not center.Instance.Anchored then return nil end
	local sampleDist = self.width * 0.55
	for _, axis in { Vector3.xAxis, -Vector3.xAxis, Vector3.zAxis, -Vector3.zAxis } do
		local sample = Workspace:Raycast(column + axis * sampleDist, down, self.params)
		if not sample or sample.Normal.Y < minNormal or math.abs(sample.Position.Y - center.Position.Y) > 1.6 then
			return nil
		end
		if sample.Instance:IsA("BasePart") and not sample.Instance.Anchored then return nil end
	end
	local restHeight = rec.cfg.GroundHipHeight + rec.cfg.ColliderSize.Y * 0.5
	local touchdown = center.Position + UP * restHeight
	local boxSize = Vector3.new(self.width, self.height, self.width)
	if #Workspace:GetPartBoundsInBox(CFrame.new(touchdown), boxSize, self.overlap) > 0 then return nil end
	if self:_blocked(column, touchdown - column) then return nil end
	return touchdown
end

function WildAirNavigation:Landing(habitat, goal)
	local rec = self.record
	local pos = rec.hrp.Position
	local velocity = flat(rec.hrp.AssemblyLinearVelocity)
	local heading = flat(rec.hrp.CFrame.LookVector).Unit
	local brakingPoint = pos + velocity / rec.cfg.BrakeDecelerationRate
	if not goal then
		for _, angle in LAND_OFFSETS do
			local column = angle == 0 and brakingPoint or (pos + rotate(heading, angle) * 30)
			if flat(column - habitat.part.Position).Magnitude < habitat.habitatRadius - 4
				and not self:_blocked(pos, column - pos) then
				goal = self:_landingSurface(column)
				if goal then break end
			end
		end
	end
	if not goal then return nil end

	local distance = flat(goal - pos).Magnitude
	if distance > self.width * 0.45 then
		-- Continue braking if the predicted stopping point reaches the clearing.
		if flat(goal - brakingPoint).Magnitude <= self.width * 0.4 then
			return { mode = "Hover" }, goal
		end
		local intent, blocked = self:Guide(habitat, Vector3.new(goal.X, pos.Y, goal.Z), math.clamp(distance * 0.48, 5, 14), true)
		if blocked then return intent end
		return intent, goal
	end
	if velocity.Magnitude > 4 then return { mode = "Hover" }, goal end
	local surface = self:_landingSurface(pos)
	if not surface then return nil end
	local height = pos.Y - surface.Y
	return { mode = "Land", climb = -math.clamp(height / 48, 0.12, 0.36) }, goal
end

return WildAirNavigation

