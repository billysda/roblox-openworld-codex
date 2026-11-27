#!/usr/bin/env python3
"""Generate candidate Luau from EXPORTED LIVE Studio Sources, not old snapshots.
Usage:
  python make_hybrid_candidate.py --flight <actual FlightController Source>
    --animation <actual server animation Source> --out-dir <NEW empty directory>
Never writes originals. Exact anchors or abort. Review diff before installing.
Only compatible with the v023-shaped controller; no guessing alternative layouts.
"""
import argparse
import difflib
import hashlib
from pathlib import Path

def sha(s):
    return hashlib.sha256(s.encode("utf-8")).hexdigest()

def once(s, old, new, tag):
    n = s.count(old)
    if n != 1:
        raise ValueError(f"{tag}: expected exactly 1 anchor, found {n}; stop and send live Source to ChatGPT")
    return s.replace(old, new, 1)

def flight_patch(s):
    s = once(s, '''local GroundCollisionV022 = require(script.Parent:WaitForChild("GroundCollisionV022"))
local collisionV022 = GroundCollisionV022.new(wyvern, dtRoot)''', '''-- v030: geometry is authored in Edit; no runtime collider constructor.
local HybridGroundV030 = require(script.Parent:WaitForChild("HybridGroundV030"))
local hybrid = HybridGroundV030.new(wyvern, dtRoot, linearVelocity, alignOrientation, groundV01)
hybrid:DisableAll()
local resetting = true
local resetInProgress = false''', "authority init")

    s = once(s, '''local function resetToAerialSpawn()
    motionState = "FLIGHT"''', '''local function resetToAerialSpawn()
    if resetInProgress then return end
    resetInProgress = true
    resetting = true
    hybrid:DisableAll()
    motionState = "FLIGHT"''', "reset start")
    # Original reset has a yield; keep it guarded against Heartbeat.
    s = once(s, '    collisionV022:SetActive(false)\n', '', "remove reset collision rewrite")
    s = once(s, '''\tsetAssemblyAnchored(false)
\tpcall(function() dtRoot:SetNetworkOwner(nil) end)
end''', '''\tsetAssemblyAnchored(false)
\tpcall(function() dtRoot:SetNetworkOwner(nil) end)
    hybrid:EnterAir(WyvernFlightConfig.SpawnHeading * currentSpeed, dtRoot.CFrame)
    dtRoot:SetAttribute("Wyvern_MotionState", motionState)
    resetting = false
    resetInProgress = false
end''', "reset finish")

    s = once(s, '''    local clearance = sensor.clearance

    if motionState == "FLIGHT" then''', '''    -- Sensor geometry stays unchanged for approach; clearance is now
    -- relative to the measured R15 HRP rest height, not the old sphere.
    local clearance = sensor.groundY
        and (dtRoot.Position.Y - sensor.groundY - hybrid:GetRestRootHeight())
        or math.huge

    if motionState == "FLIGHT" then''', "landing height")

    s = once(s, '''            groundLostTime = 0
            setGroundHorizontalDrive(true)
        end

        -- Near the floor, let gravity and the ALWAYS-ACTIVE physical collider
        -- handle vertical touchdown; stop LinearVelocity fighting the ground.
        if motionState == "LANDING" and clearance <= 0.75 then
            setGroundHorizontalDrive(true)
            velocity = Vector3.new(velocity.X, 0, velocity.Z)
        end
        return velocity, orientation''', '''            groundLostTime = 0
            -- The Heartbeat will hand off to Humanoid in this same update.
        end
        return velocity, orientation''', "landing handoff")

    # Remove Legacy ground movement and recovery. Flight/Approach/Landing/Takeoff remain.
    begin = '    -- Ground continuity: keep physical collider always active. On a cliff,'
    end = '\n    return defaultVelocity, defaultOrientation\nend\n'
    if s.count(begin) != 1 or s.count(end) != 1:
        raise ValueError("legacy ground block: unrecognized Source; no outputs written")
    i = s.index(begin)
    j = s.index(end, i)
    old_ground = s[i:j]
    for token in ('if motionState == "GROUND_RECOVERY" then', 'groundV01:ProbeObstacle', 'if motionState == "GROUNDED_IDLE" or motionState == "GROUNDED_RUN" then'):
        if token not in old_ground:
            raise ValueError("legacy block differs: "+token)
    s = s[:i] + '    -- Ground motion is delegated to hybrid:Step in Heartbeat.\n' + s[j:]

    s = once(s, '''if inputPacket.boost == true and motionState ~= "GROUNDED_IDLE" and motionState ~= "GROUNDED_RUN" and not isBoosting and boostCooldownTimer <= 0 then''',
        '''if inputPacket.boost == true and (motionState == "FLIGHT" or motionState == "APPROACH" or motionState == "LANDING") and not isBoosting and boostCooldownTimer <= 0 then''', "separate sprint from air boost")

    s = once(s, '''RunService.Heartbeat:Connect(function(dt)
\tdt = math.clamp(dt, 0.001, 0.1)''', '''RunService.Heartbeat:Connect(function(dt)
\tdt = math.clamp(dt, 0.001, 0.1)
    if resetting then return end

    -- Ground-only branch runs BEFORE the R4.1/R4.2 air math. Native
    -- Humanoid handles slopes, step-up, freefall and support. No spherecast
    -- brake or custom LinearVelocity fighting it; camera aim is ignored.
    if hybrid.ground then
        if playerInputs.vertical > 0.5 then
            local yaw, forward, speed = hybrid:GetTakeoffSeed()
            currentYaw = yaw
            currentFlightDir = forward
            currentSpeed = math.max(18, speed)
            currentPitch = 0
            currentRoll = 0
            currentTurnInput = 0
            currentYawRate = 0
            currentVerticalVel = TAKEOFF_VERTICAL_SPEED
            takeoffTime = 0
            groundMoveSpeed = 0
            isBoosting = false
            boostTimer = 0
            boostElapsed = 0
            boostStage = "NORMAL"
            setGroundHorizontalDrive(false)
            local orientation = CFrame.fromEulerAnglesYXZ(0, yaw, 0)
            hybrid:EnterAir(forward * currentSpeed + Vector3.new(0, TAKEOFF_VERTICAL_SPEED, 0), orientation)
            motionState = "TAKEOFF"
            dtRoot:SetAttribute("Wyvern_GroundSpeed", 0)
            dtRoot:SetAttribute("Wyvern_MotionState", motionState)
            return
        end
        motionState, groundMoveSpeed = hybrid:Step(dt, playerInputs,
            GROUND_RUN_SPEED, GROUND_SPRINT_SPEED, GROUND_TURN_RATE)
        local yaw = hybrid:GetTakeoffSeed()
        currentYaw = yaw
        dtRoot:SetAttribute("Wyvern_MotionState", motionState)
        dtRoot:SetAttribute("Wyvern_GroundSpeed", groundMoveSpeed)
        dtRoot:SetAttribute("Wyvern_CanLand", false)
        dtRoot:SetAttribute("Wyvern_ObstacleDistance", -1)
        dtRoot:SetAttribute("Wyvern_AlwaysCollidable", hybrid.hrp.CanCollide)
        dtRoot:SetAttribute("Wyvern_PhysicalSupportOnly", false)
        dtRoot:SetAttribute("Flight_Speed", groundMoveSpeed)
        dtRoot:SetAttribute("Flight_Heading", math.deg(yaw))
        dtRoot:SetAttribute("Flight_Yaw", math.deg(yaw))
        dtRoot:SetAttribute("Flight_CurrentRoll", 0)
        dtRoot:SetAttribute("Flight_IsBoosting", false)
        dtRoot:SetAttribute("Flight_BoostStage", "NORMAL")
        return
    end''', "exclusive ground tick")

    s = once(s, '''    linearVelocity.VectorVelocity = velocityCommand
    alignOrientation.CFrame = orientationCommand
    collisionV022:SetActive(motionState == "GROUNDED_RUN"
        or motionState == "GROUNDED_IDLE" or motionState == "GROUND_RECOVERY")
    dtRoot:SetAttribute("Wyvern_MotionState", motionState)''',
        '''    if motionState == "GROUNDED_IDLE" then
        isBoosting = false
        boostTimer = 0
        boostElapsed = 0
        boostStage = "NORMAL"
        hybrid:EnterGround()
        motionState, groundMoveSpeed = hybrid:Step(dt, playerInputs,
            GROUND_RUN_SPEED, GROUND_SPRINT_SPEED, GROUND_TURN_RATE)
    else
        linearVelocity.VectorVelocity = velocityCommand
        alignOrientation.CFrame = orientationCommand
    end
    dtRoot:SetAttribute("Wyvern_MotionState", motionState)''', "touchdown switch")
    s = once(s, 'dtRoot:SetAttribute("Wyvern_AlwaysCollidable", collisionV022.proxy.CanCollide)',
        'dtRoot:SetAttribute("Wyvern_AlwaysCollidable", hybrid.hrp.CanCollide)', "collider telemetry")
    s = once(s, 'dtRoot:SetAttribute("Wyvern_PhysicalSupportOnly", true)',
        'dtRoot:SetAttribute("Wyvern_PhysicalSupportOnly", not hybrid.ground)', "support telemetry")
    s = once(s, '''    dtRoot:SetAttribute("Wyvern_CanLand", sensedGround.valid
        and sensedGround.clearance > 0.25 and sensedGround.clearance <= 30)''',
        '''    local adjustedClearance = sensedGround.groundY
        and (dtRoot.Position.Y - sensedGround.groundY - hybrid:GetRestRootHeight())
        or math.huge
    dtRoot:SetAttribute("Wyvern_GroundClearance", sensedGround.valid and adjustedClearance or -999)
    dtRoot:SetAttribute("Wyvern_CanLand", not hybrid.ground and sensedGround.valid
        and adjustedClearance > 0.25 and adjustedClearance <= 25)''', "landing hint calibration")
    if "collisionV022" in s:
        raise ValueError("Unexpected residual collider constructor or use")
    return s

def animation_patch(s):
    # Preserve ALL live fallback/asset IDs, playback and phase telemetry.
    s = once(s, 'local animCtrl = wyvern:WaitForChild("AnimationController", 10)',
        'local animCtrl = wyvern:WaitForChild("Humanoid", 10)', "server Animator location")
    return s

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--flight", required=True, type=Path)
    ap.add_argument("--animation", required=True, type=Path)
    ap.add_argument("--out-dir", required=True, type=Path)
    args = ap.parse_args()
    if args.out_dir.exists():
        raise SystemExit("STOP: out-dir must be new, never overwrite files")
    originals = [args.flight.read_text(encoding="utf-8-sig"), args.animation.read_text(encoding="utf-8-sig")]
    try:
        candidates = [flight_patch(originals[0]), animation_patch(originals[1])]
    except (ValueError, IndexError) as e:
        raise SystemExit(f"STOP: {e}")
    names = ["FlightController.server.lua", "FlightAnimationServerV022.server.lua"]
    args.out_dir.mkdir(parents=True, exist_ok=False)
    for name, before, after in zip(names, originals, candidates):
        (args.out_dir/name).write_text(after, encoding="utf-8")
        diff = "".join(difflib.unified_diff(before.splitlines(True), after.splitlines(True),
                    fromfile="LIVE/"+name, tofile="CANDIDATE/"+name))
        (args.out_dir/(name+".diff")).write_text(diff, encoding="utf-8")
        print(name, "live text SHA256:", sha(before), "candidate:", sha(after))
    print("Generated candidates ONLY; nothing installed in Studio.")

if __name__ == "__main__":
    main()
