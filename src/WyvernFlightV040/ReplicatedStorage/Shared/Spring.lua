-- Spring.lua
-- Oscilador armonico analitico independiente del framerate para escalares y Vector3.

local Spring = {}
Spring.__index = Spring

local EPSILON = 1e-4

function Spring.new(initialValue)
	local self = setmetatable({}, Spring)
	local zero = initialValue and (initialValue * 0) or 0
	self.Position = initialValue or 0
	self.Velocity = zero
	self.Target = initialValue or 0
	self.Speed = 10.0
	self.Damper = 1.0
	return self
end

function Spring:Reset(value)
	self.Position = value
	self.Target = value
	self.Velocity = value * 0
end

function Spring:Step(dt)
	local speed = math.max(self.Speed, 0.001)
	local d = math.max(self.Damper, 0.01)
	local h = math.clamp(dt, 0, 0.1) * speed
	if h <= 0 then
		return self.Position
	end

	local pos0 = self.Position
	local vel0 = self.Velocity
	local target = self.Target
	local d2 = d * d
	local expDecay
	local c0, c1

	if d2 < 0.9999 then
		local root = math.sqrt(1 - d2)
		expDecay = math.exp(-d * h) / root
		c0 = expDecay * math.cos(root * h)
		c1 = expDecay * math.sin(root * h)
		local factor = root * c0 + d * c1
		self.Position = factor * pos0 + (1 - factor) * target + (c1 / speed) * vel0
		self.Velocity = -speed * c1 * pos0 + speed * c1 * target + (root * c0 - d * c1) * vel0
	elseif d2 <= 1.0001 then
		expDecay = math.exp(-d * h)
		c0 = expDecay
		c1 = expDecay * h
		local factor = c0 + d * c1
		self.Position = factor * pos0 + (1 - factor) * target + (c1 / speed) * vel0
		self.Velocity = -speed * c1 * pos0 + speed * c1 * target + (c0 - d * c1) * vel0
	else
		local root = math.sqrt(d2 - 1)
		local e1 = math.exp((-d + root) * h) / (2 * root)
		local e2 = math.exp((-d - root) * h) / (2 * root)
		c0 = e1 + e2
		c1 = e1 - e2
		local factor = root * c0 + d * c1
		self.Position = factor * pos0 + (1 - factor) * target + (c1 / speed) * vel0
		self.Velocity = -speed * c1 * pos0 + speed * c1 * target + (root * c0 - d * c1) * vel0
	end

	return self.Position
end

function Spring:IsSettled()
	if typeof(self.Position) == "Vector3" then
		return (self.Position - self.Target).Magnitude <= EPSILON and self.Velocity.Magnitude <= EPSILON
	end
	return math.abs(self.Position - self.Target) <= EPSILON and math.abs(self.Velocity) <= EPSILON
end

return Spring
