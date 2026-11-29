-- DragonIKStub.lua
-- Hooks extensibles para movimiento procedural limpio en PreSimulation (cola curva + anticipacion cuello/cabeza).
-- Respeta estrictamente la pose base del Animator retirando el ultimo offset antes de acumular.

local DragonIKStub = {}
DragonIKStub.__index = DragonIKStub

local TAIL_NAMES = { "Cola_1_076", "Cola_2_077", "Cola_3_078", "Cola_4_079", "Cola_5_080", "Cola_6_081", "Cola_7_082" }
local TAIL_WEIGHTS = { 0.16, 0.16, 0.15, 0.15, 0.14, 0.13, 0.11 }
local TAIL_TAUS = { 0.08, 0.13, 0.18, 0.24, 0.30, 0.36, 0.44 }
local NECK_NAMES = { "Cuello_1_025", "Cuello_2_026", "Cuello_3_027" }
local NECK_WEIGHTS = { 0.30, 0.35, 0.35 }

function DragonIKStub.new(rigRoot)
	local self = setmetatable({}, DragonIKStub)
	self.rigRoot = rigRoot
	self.tailRecords = {}
	self.neckRecords = {}
	self.headRecord = nil
	self.allRecords = {}
	self.active = false

	local function addRec(name)
		local bone = rigRoot and rigRoot:FindFirstChild(name, true)
		if bone and bone:IsA("Bone") then
			local rec = { bone = bone, yaw = 0, pitch = 0, lastOffset = CFrame.identity, lastWritten = nil }
			table.insert(self.allRecords, rec)
			return rec
		end
		return nil
	end

	for _, nm in ipairs(TAIL_NAMES) do
		table.insert(self.tailRecords, addRec(nm) or false)
	end
	for _, nm in ipairs(NECK_NAMES) do
		table.insert(self.neckRecords, addRec(nm) or false)
	end
	self.headRecord = addRec("Cabeza_028")
	return self
end

function DragonIKStub:Restore()
	for _, rec in ipairs(self.allRecords) do
		if rec.bone.Parent and rec.lastWritten and rec.bone.Transform == rec.lastWritten then
			rec.bone.Transform = rec.bone.Transform * rec.lastOffset:Inverse()
		end
		rec.lastOffset = CFrame.identity
		rec.lastWritten = nil
		rec.yaw = 0
		rec.pitch = 0
	end
	self.active = false
end

local function stepBone(rec, targetYawDeg, targetPitchDeg, tau, dt)
	if not rec or not rec.bone.Parent then return end
	local alpha = 1 - math.exp(-dt / math.max(tau, 0.01))
	rec.yaw += (targetYawDeg - rec.yaw) * alpha
	rec.pitch += (targetPitchDeg - rec.pitch) * alpha

	local offset = CFrame.Angles(0, math.rad(rec.yaw), 0) * CFrame.Angles(math.rad(rec.pitch), 0, 0)
	local base = rec.bone.Transform
	if rec.lastWritten and base == rec.lastWritten then
		base *= rec.lastOffset:Inverse()
	end
	rec.bone.Transform = base * offset
	rec.lastOffset = offset
	rec.lastWritten = rec.bone.Transform
end

function DragonIKStub:StepPreSimulation(dt, enabled, motionState, yawRateDegPerSec, turnIntent, pitchIntent)
	if not enabled then
		if self.active then self:Restore() end
		return
	end
	dt = math.clamp(dt, 0.001, 0.1)
	self.active = true

	local isAir = (motionState == "FLIGHT" or motionState == "TAKEOFF")
	local turnNorm = math.clamp((yawRateDegPerSec or 0) / 36.0, -1, 1)
	local swayT = os.clock() * math.pi * 2 * 0.55

	local tailSpanDeg = isAir and 38.0 or 20.0
	for i, rec in ipairs(self.tailRecords) do
		if rec then
			local baseYaw = -turnNorm * tailSpanDeg * TAIL_WEIGHTS[i]
			local sway = math.sin(swayT - i * 0.4) * (isAir and 1.6 or 0.7) * (i / #self.tailRecords)
			stepBone(rec, baseYaw + sway, 0, TAIL_TAUS[i], dt)
		end
	end

	local neckSpanDeg = isAir and 14.0 or 8.0
	for i, rec in ipairs(self.neckRecords) do
		if rec then
			stepBone(rec, (turnIntent or 0) * neckSpanDeg * NECK_WEIGHTS[i], 0, 0.12 - i * 0.02, dt)
		end
	end
	if self.headRecord then
		stepBone(self.headRecord, (turnIntent or 0) * 8.0, (pitchIntent or 0) * (isAir and 5.0 or 2.0), 0.08, dt)
	end
end

function DragonIKStub:Destroy()
	self:Restore()
	table.clear(self.allRecords)
	table.clear(self.tailRecords)
	table.clear(self.neckRecords)
	self.headRecord = nil
end

return DragonIKStub
