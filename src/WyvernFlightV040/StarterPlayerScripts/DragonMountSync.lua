-- DragonMountSync.lua
-- Sincronizacion visual acotada del jinete respecto al hueso de espalda animado en el cliente.
-- El servidor conserva SIEMPRE la posicion autoritativa; aqui solo se aplica un micro-ajuste visual seguro.

local Players = game:GetService("Players")

local DragonMountSync = {}
DragonMountSync.__index = DragonMountSync

function DragonMountSync.new(config, hrp, rigRoot)
	local self = setmetatable({}, DragonMountSync)
	self.cfg = config
	self.hrp = hrp
	self.rigRoot = rigRoot
	self.neckBone = rigRoot and (rigRoot:FindFirstChild("Pecho_3_024", true) or rigRoot:FindFirstChild("Pecho_2_023", true))
	self.restBoneLocalY = nil
	if self.neckBone and self.neckBone:IsA("Bone") then
		self.restBoneLocalY = self.hrp.CFrame:PointToObjectSpace(self.neckBone.TransformedWorldCFrame.Position).Y
	end
	return self
end

function DragonMountSync:UpdateVisual(riderUserId, allowClientAttachmentNudge)
	if not self.hrp or not self.hrp.Parent then return end
	if not riderUserId or riderUserId <= 0 then return end

	local att = self.hrp:FindFirstChild("WyvernRiderMountAttachment")
	if not att or not att:IsA("Attachment") then return end

	if allowClientAttachmentNudge and Players.LocalPlayer.UserId == riderUserId and self.neckBone and self.restBoneLocalY then
		local curY = self.hrp.CFrame:PointToObjectSpace(self.neckBone.TransformedWorldCFrame.Position).Y
		local deltaY = math.clamp(curY - self.restBoneLocalY, -self.cfg.VisualMountMaxOffsetStuds, self.cfg.VisualMountMaxOffsetStuds)
		att.Position = self.cfg.SaddleLocalOffsetFromHRP + Vector3.new(0, deltaY * 0.55, 0)
	elseif att.Position ~= self.cfg.SaddleLocalOffsetFromHRP then
		att.Position = self.cfg.SaddleLocalOffsetFromHRP
	end
end

function DragonMountSync:Destroy()
	self.neckBone = nil
end

return DragonMountSync
