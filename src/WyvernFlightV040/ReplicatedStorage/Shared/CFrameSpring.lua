-- CFrameSpring.lua
-- Resorte rotacional sobre SO(3) usando slerp amortiguado independiente del framerate.

local CFrameSpring = {}
CFrameSpring.__index = CFrameSpring

local function wrapPi(angle)
	return (angle + math.pi) % (2 * math.pi) - math.pi
end

function CFrameSpring.new(initialCFrame, speed, damper)
	local self = setmetatable({}, CFrameSpring)
	local initRot = (initialCFrame or CFrame.identity).Rotation
	self.Current = initRot
	self.Target = initRot
	self.AngularVelocity = Vector3.zero
	self.Speed = speed or 12.0
	self.Damper = damper or 0.9
	return self
end

function CFrameSpring:Reset(cf)
	local rot = (cf or CFrame.identity).Rotation
	self.Current = rot
	self.Target = rot
	self.AngularVelocity = Vector3.zero
end

function CFrameSpring:Step(dt)
	local clampedDt = math.clamp(dt, 0.001, 0.1)
	local targetRot = self.Target.Rotation
	local delta = self.Current:ToObjectSpace(targetRot)
	local axis, angle = delta:ToAxisAngle()
	angle = wrapPi(angle)

	if axis.Magnitude < 1e-5 or math.abs(angle) < 1e-5 then
		axis = Vector3.yAxis
		angle = 0
	else
		axis = axis.Unit
	end

	local worldError = self.Current:VectorToWorldSpace(axis * angle)
	local omega = math.max(self.Speed, 0.1)
	local k = omega * omega
	local c = 2 * math.max(self.Damper, 0.1) * omega

	local subSteps = 2
	local subDt = clampedDt / subSteps
	for _ = 1, subSteps do
		local accel = worldError * k - self.AngularVelocity * c
		self.AngularVelocity += accel * subDt
		local stepAngle = self.AngularVelocity.Magnitude * subDt
		if stepAngle > 1e-5 then
			local stepAxis = self.AngularVelocity.Unit
			self.Current = (CFrame.fromAxisAngle(stepAxis, stepAngle) * self.Current).Rotation
			local rem = self.Current:ToObjectSpace(targetRot)
			local rAxis, rAngle = rem:ToAxisAngle()
			rAngle = wrapPi(rAngle)
			if rAxis.Magnitude > 1e-5 then
				worldError = self.Current:VectorToWorldSpace(rAxis.Unit * rAngle)
			else
				worldError = Vector3.zero
			end
		end
	end

	self.Current = self.Current:Orthonormalize()
	return self.Current
end

return CFrameSpring
