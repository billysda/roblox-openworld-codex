-- DragonAttributes.lua
-- Contrato unico de atributos compartidos entre Fisica, Replicacion, Animaciones y FlightCamera V031.

local DragonAttributes = {
	-- Identidad de variante y entidad (V044 Multi-Variant)
	VariantId = "Wyvern_VariantId",
	IsDragon = "Wyvern_IsDragon",
	EntityId = "Wyvern_EntityId",

	-- Autoridad y version activa
	ArchitectureVersion = "Wyvern_V040Version",
	PhysicsAuthority = "Wyvern_PhysicsAuthority",
	PhysicsAuthorityMode = "Wyvern_AuthorityMode",
	MotionState = "Wyvern_MotionState",

	-- Montura autoritativa (compatible con FlightCamera V031)
	MountState = "Wyvern_MountState",
	MountSessionId = "Wyvern_MountSessionId",
	RiderUserId = "Wyvern_RiderUserId",
	RiderName = "Wyvern_RiderName",
	MountCreatedAt = "Wyvern_MountCreatedAt",
	ActiveMountConnections = "Wyvern_ActiveMountConnections",

	-- Estado de locomocion / vuelo
	FlightState = "Flight_State",
	FlightSpeed = "Flight_Speed",
	FlightVerticalSpeed = "Flight_VerticalSpeed",
	FlightBaseSpeed = "Flight_BaseSpeed",
	FlightDiveSpeed = "Flight_DiveSpeed",
	FlightBoostSpeed = "Flight_BoostSpeed",
	FlightPitch = "Flight_Pitch",
	FlightRoll = "Flight_Roll",
	FlightCurrentRoll = "Flight_CurrentRoll",
	FlightYaw = "Flight_Yaw",
	FlightHeading = "Flight_Heading",
	FlightHeadingDeltaPerSecond = "Flight_HeadingDeltaPerSecond",
	FlightIsBoosting = "Flight_IsBoosting",
	FlightBoostStage = "Flight_BoostStage",
	FlightBoostCooldown = "Flight_BoostCooldown",
	FlightBoostImpulseTick = "Flight_BoostImpulseTick",
	FlightIsTurning = "Flight_IsTurning",
	FlightAimTurnIntent = "Flight_AimTurnIntent",
	FlightAimPitchIntent = "Flight_AimPitchIntent",
	FlightAimYawError = "Flight_AimYawError",
	FlightAimPitchError = "Flight_AimPitchError",

	-- Tierra / aterrizaje
	GroundSpeed = "Wyvern_GroundSpeed",
	RunNominalSpeed = "Wyvern_RunNominalSpeed",
	RunSprintSpeed = "Wyvern_RunSprintSpeed",
	CanLand = "Wyvern_CanLand",
	EffectiveClearance = "Wyvern_EffectiveClearance",
	ContactType = "Wyvern_ContactType",
	LastTransitionReason = "Wyvern_LastTransitionReason",
	IsHovering = "Wyvern_IsHovering",
	HoverStable = "Wyvern_HoverStable",

	-- Fase de carrera y animacion (leidos por FlightCamera V031)
	RunPhaseLocal = "Wyvern_RunPhaseLocal",
	RunPhaseBase = "Wyvern_RunPhaseBase",
	RunPhaseRate = "Wyvern_RunPhaseRate",
	RunPhaseStamp = "Wyvern_RunPhaseStamp",
	ClientAnimation = "Wyvern_ClientAnimation",
	ProceduralMotionEnabled = "Wyvern_ProceduralMotionEnabled",

	-- Diagnostico y seguridad Config B
	SanityStrikes = "Wyvern_SanityStrikes",
	LastCorrectionReason = "Wyvern_LastCorrectionReason",
	SyncOwnerUserId = "Wyvern_SyncOwnerUserId",

	-- V047: Estados salvajes, propiedad y habitat
	OwnershipState = "Wyvern_OwnershipState", -- "Wild" | "Tamed"
	ControlState = "Wyvern_ControlState", -- "Autonomous" | "Mounted"
	BehaviorState = "Wyvern_BehaviorState", -- "WILD_IDLE" | "WILD_WANDER" | "WILD_OBSERVE" | "WILD_RETURN" | "WILD_WAIT"
	OwnerUserId = "Wyvern_OwnerUserId",
	HabitatId = "Wyvern_HabitatId",
	Temperament = "Wyvern_Temperament",
	AllowFlight = "Wyvern_AllowFlight",
	ObserveTargetUserId = "Wyvern_ObserveTargetUserId",
}

return DragonAttributes
