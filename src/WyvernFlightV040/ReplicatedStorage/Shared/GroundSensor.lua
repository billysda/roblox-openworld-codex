-- GroundSensor.lua
-- Sondeo modular de terreno, paredes y actitud de pendiente para fisica (1-5 sondas) y visual (4 sondas).

local Workspace = game:GetService("Workspace")

local GroundSensor = {}

local FOOTPRINT_PROBES = {
	Center = Vector3.new(0, 0, 0),
	FrontLeft = Vector3.new(-2.8, 0, -4.2),
	FrontRight = Vector3.new(2.8, 0, -4.2),
	RearLeft = Vector3.new(-2.8, 0, 4.2),
	RearRight = Vector3.new(2.8, 0, 4.2),
}

function GroundSensor.BuildExcludeParams(excludedInstances)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = excludedInstances or {}
	params.RespectCanCollide = true
	params.IgnoreWater = true
	return params
end

--- Evalua suelo caminable bajo la entidad fisica y devuelve altura libre relativa al reposo calibrado.
function GroundSensor.SenseSurface(rootCFrame, restCenterHeight, maxRayLen, maxSlopeNormalY, params)
	local rootPos = rootCFrame.Position
	local rayOriginOffset = 12.0
	local totalRayLen = (maxRayLen or 10.5) + rayOriginOffset

	local centerHit = Workspace:Raycast(
		Vector3.new(rootPos.X, rootPos.Y + rayOriginOffset, rootPos.Z),
		Vector3.new(0, -totalRayLen, 0),
		params
	)

	if centerHit and centerHit.Position.Y > rootPos.Y + 0.5 then
		centerHit = nil
	end

	local validHits = 0
	local frontHit = false
	local rearHit = false
	local normSum = Vector3.zero
	local minY, maxY = math.huge, -math.huge

	for key, offset in pairs(FOOTPRINT_PROBES) do
		local wp = rootCFrame:PointToWorldSpace(offset)
		local origin = Vector3.new(wp.X, rootPos.Y + rayOriginOffset, wp.Z)
		local hit = Workspace:Raycast(origin, Vector3.new(0, -totalRayLen, 0), params)
		if hit and hit.Position.Y <= rootPos.Y + 1.5 and hit.Normal.Y >= maxSlopeNormalY then
			validHits += 1
			normSum += hit.Normal
			minY = math.min(minY, hit.Position.Y)
			maxY = math.max(maxY, hit.Position.Y)
			if key == "FrontLeft" or key == "FrontRight" then
				frontHit = true
			elseif key == "RearLeft" or key == "RearRight" then
				rearHit = true
			end
		end
	end

	local groundY = nil
	local normal = Vector3.yAxis
	local centerWalkable = false

	if centerHit then
		groundY = centerHit.Position.Y
		normal = centerHit.Normal
		centerWalkable = centerHit.Normal.Y >= maxSlopeNormalY
	elseif validHits >= 2 then
		groundY = (minY + maxY) * 0.5
		normal = normSum.Unit
		centerWalkable = normal.Y >= maxSlopeNormalY
	end

	if not groundY then
		return {
			hasHit = false,
			walkable = false,
			groundY = nil,
			clearance = math.huge,
			normal = Vector3.yAxis,
			hitCount = validHits,
			heightSpread = 0,
		}
	end

	local clearance = rootPos.Y - groundY - restCenterHeight
	local spread = (validHits >= 2) and (maxY - minY) or 0
	local footprintWalkable = centerWalkable and (validHits >= 3 or (validHits >= 2 and spread <= 3.5))
		or (frontHit and rearHit and normal.Y >= maxSlopeNormalY and spread <= 4.5)

	return {
		hasHit = true,
		walkable = footprintWalkable,
		groundY = groundY,
		clearance = clearance,
		normal = (validHits > 0 and normSum.Magnitude > 0.01) and normSum.Unit or normal,
		hitCount = validHits,
		heightSpread = spread,
	}
end

--- Sonda frontal volumetrica para evitar empotramientos contra paredes o riscos en vuelo.
function GroundSensor.ProbeForwardObstacle(rootCFrame, speed, params)
	local fwd = rootCFrame.LookVector
	if fwd.Magnitude < 1e-3 or speed < 1.0 then
		return { blocked = false, distance = math.huge, normal = Vector3.yAxis }
	end
	local brakingAccel = 65.0
	local lookAhead = math.clamp(speed * speed / (2 * brakingAccel) + 4.5, 5.0, 26.0)
	local origin = rootCFrame.Position
	local hit = Workspace:Spherecast(origin, 1.8, fwd.Unit * lookAhead, params)
	if not hit then
		return { blocked = false, distance = math.huge, normal = Vector3.yAxis }
	end
	local isWall = hit.Normal.Y < 0.65
	return {
		blocked = isWall,
		distance = hit.Distance,
		normal = hit.Normal,
	}
end

--- 4 sondas verticales locales para calcular cabeceo y alabeo visual del rig sobre pendientes.
function GroundSensor.MeasureFourPointAttitude(yawOnlyCF, probeOffsets, maxPitchRad, maxRollRad, params)
	local originY = yawOnlyCF.Position.Y + 12.0
	local dir = Vector3.new(0, -26.0, 0)

	local function rayY(localOffset)
		local p = yawOnlyCF:PointToWorldSpace(localOffset)
		local hit = Workspace:Raycast(Vector3.new(p.X, originY, p.Z), dir, params)
		return hit and hit.Position.Y or nil
	end

	local yF = rayY(probeOffsets.Front)
	local yB = rayY(probeOffsets.Back)
	local yL = rayY(probeOffsets.Left)
	local yR = rayY(probeOffsets.Right)

	local pitch = 0.0
	if yF and yB then
		local length = (probeOffsets.Front - probeOffsets.Back).Magnitude
		if length > 0.1 then
			pitch = math.clamp(math.atan2(yF - yB, length), -maxPitchRad, maxPitchRad)
		end
	end

	local roll = 0.0
	if yL and yR then
		local width = (probeOffsets.Right - probeOffsets.Left).Magnitude
		if width > 0.1 then
			roll = math.clamp(math.atan2(yR - yL, width), -maxRollRad, maxRollRad)
		end
	end

	return pitch, roll
end

return GroundSensor
