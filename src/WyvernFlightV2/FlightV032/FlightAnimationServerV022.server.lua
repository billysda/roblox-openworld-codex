-- FlightAnimationServerV022.server.lua
-- Animaciones autoritativas y replicadas para modelo NO jugador: Workspace.wyvernfbx.
-- Soporta IDs permanentes rbxassetid://NUMERO y fallback local en Studio para pruebas.
-- V032: preserva tracks e IDs existentes y suaviza transiciones FlightLoop -> Run / Idle2.
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local KeyframeSequenceProvider = game:GetService("KeyframeSequenceProvider")

local wyvern = Workspace:WaitForChild("wyvernfbx", 15)
if not wyvern then error("Falta el Gran Wyvern de Tierra") end
local root = wyvern:WaitForChild("DT_Root", 10)
local animCtrl = wyvern:WaitForChild("Humanoid", 10)
local animator = animCtrl and animCtrl:WaitForChild("Animator", 10)
local folder = wyvern:WaitForChild("Animations", 10)
local cfg = require(ReplicatedStorage:WaitForChild("WyvernFlightV2")
    :WaitForChild("Config"):WaitForChild("WyvernFlightConfig"))

assert(root and animator and folder, "Falta Root, Animator o carpeta Animations")

local function publishedId(value)
    if type(value) ~= "string" then return nil end
    local digits = value:match("^rbxassetid://(%d+)$") or value:match("^(%d+)$")
    if digits and tonumber(digits) and tonumber(digits) > 0 then
        return "rbxassetid://" .. digits
    end
    return nil
end

local function resolveAnimId(animInstance, kfsName)
    if not animInstance then return nil end
    local pub = publishedId(animInstance.AnimationId)
    if pub then
        print(string.format("[WYV-ANIM-SERVER] Usando asset permanente para %s: %s", animInstance.Name, pub))
        return pub
    end
    -- Fallback de sesión en Studio: registrar KeyframeSequence original de ServerStorage
    local animSaves = ServerStorage:FindFirstChild("RBX_ANIMSAVES")
    local wyvSaves = animSaves and animSaves:FindFirstChild("wyvernfbx")
    local kfs = wyvSaves and wyvSaves:FindFirstChild(kfsName)
    if kfs then
        local ok, hash = pcall(function()
            return KeyframeSequenceProvider:RegisterKeyframeSequence(kfs)
        end)
        if ok and hash then
            print(string.format("[WYV-ANIM-SERVER] Registrado KeyframeSequence local para %s: %s", kfsName, hash))
            -- Asignar el hash vivo a la instancia Animation para que clientes e inspectores lo vean
            animInstance.AnimationId = hash
            return hash
        else
            warn(string.format("[WYV-ANIM-SERVER] Falló registro de KeyframeSequence %s: %s", kfsName, tostring(hash)))
        end
    else
        warn(string.format("[WYV-ANIM-SERVER] No se encontró KeyframeSequence %s en ServerStorage.RBX_ANIMSAVES.wyvernfbx", kfsName))
    end
    return nil
end

local idle = folder:FindFirstChild("Idle2")
local run = folder:FindFirstChild("Run")
local flightAnim = folder:FindFirstChild("FlightLoop")

local flightId = publishedId(cfg.AnimationId) or (flightAnim and publishedId(flightAnim.AnimationId))
local idleId = resolveAnimId(idle, "wyvern_idle2_from_hoy_Scene")
local runId = resolveAnimId(run, "wyvern_run_from_hoy_Scene")

if not flightId then
    warn("[WYV-ANIM-SERVER] Falta ID de FlightLoop en WyvernFlightConfig")
    return
end

if not (idleId and runId) then
    warn("[WYV-ANIM-SERVER] No se pudieron resolver las animaciones de Idle2 y Run.")
    return
end

local function load(id, name, priority)
    local a = Instance.new("Animation")
    a.Name = "WyvernV022_" .. name
    a.AnimationId = id
    local track = animator:LoadAnimation(a)
    track.Looped = true
    track.Priority = priority
    return track
end

local tracks = {
    FlightLoop = load(flightId, "FlightLoop", Enum.AnimationPriority.Movement),
    Idle2 = load(idleId, "Idle2", Enum.AnimationPriority.Idle),
    Run = load(runId, "Run", Enum.AnimationPriority.Movement),
}

local current = nil
local function desired()
    local state = root:GetAttribute("Wyvern_MotionState")
    if state == "GROUNDED_IDLE" then return "Idle2" end
    if state == "GROUNDED_RUN" then return "Run" end
    if state == "GROUND_RECOVERY" then return "Run" end
    return "FlightLoop"
end

local function getCrossfadeSeconds(fromTrack, toTrack)
    if fromTrack == "FlightLoop" and toTrack == "Run" then
        return 0.30
    elseif fromTrack == "FlightLoop" and toTrack == "Idle2" then
        return 0.34
    elseif (fromTrack == "Idle2" or fromTrack == "Run") and toTrack == "FlightLoop" then
        return 0.24
    end
    return 0.22
end

local function computeRunRate()
    local nominal = root:GetAttribute("Wyvern_RunNominalSpeed") or 30
    local v = root.AssemblyLinearVelocity
    local actual = Vector3.new(v.X, 0, v.Z).Magnitude
    return math.clamp(actual / nominal, 0.25, 1.3)
end

local function change()
    local target = desired()
    if target == current then return end
    local fadeTime = getCrossfadeSeconds(current, target)
    if current and tracks[current] then
        tracks[current]:Stop(fadeTime)
    end
    local nextTrack = tracks[target]
    if nextTrack then
        if not nextTrack.IsPlaying then
            nextTrack:Play(fadeTime, 1, 1)
        else
            nextTrack:AdjustWeight(1, fadeTime)
        end
        if target == "Run" then
            nextTrack:AdjustSpeed(math.max(0.45, computeRunRate()))
        else
            nextTrack:AdjustSpeed(1.0)
        end
    end
    current = target
    root:SetAttribute("Wyvern_ServerAnimation", target)
end

root:GetAttributeChangedSignal("Wyvern_MotionState"):Connect(change)
change()

local timer = 0
RunService.Heartbeat:Connect(function(dt)
    timer += dt
    if timer < 0.08 then return end
    timer = 0

    if current == "Run" and tracks.Run then
        local rate = computeRunRate()
        tracks.Run:AdjustSpeed(rate)
        if tracks.Run.Length > 0 then
            root:SetAttribute("Wyvern_RunPhaseBase",
                (tracks.Run.TimePosition / tracks.Run.Length) % 1)
            root:SetAttribute("Wyvern_RunPhaseRate", rate / tracks.Run.Length)
            root:SetAttribute("Wyvern_RunPhaseStamp", Workspace:GetServerTimeNow())
            return
        end
    end
    root:SetAttribute("Wyvern_RunPhaseRate", 0)
    root:SetAttribute("Wyvern_RunPhaseBase", -1)
    root:SetAttribute("Wyvern_RunPhaseStamp", Workspace:GetServerTimeNow())
end)

print(string.format("[WYV-ANIM-PUBLISH] FlightLoop (%s), Idle2 (%s), Run (%s) cargadas por SERVIDOR (V032)",
    flightId, tostring(idleId), tostring(runId)))
