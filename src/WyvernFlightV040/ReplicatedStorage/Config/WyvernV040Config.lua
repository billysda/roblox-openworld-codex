-- WyvernV040Config.lua
-- Configuracion central de Gran Wyvern V040 (Arquitectura Desacoplada Fisico-Visual).
-- Inspira principios de HTTYD manteniendo compatibilidad de camara pesada e identidad propia.

local WyvernV040Config = {
	-- =========================================================================
	-- 0. MODO DE AUTORIDAD FISICA (Config A vs Config B - nunca simultaneos)
	-- "Server"          -> Config A: Entidad fisica simulada en servidor.
	-- "ClientDelegated" -> Config B: Entidad fisica delegada al jinete autorizado + validacion servidor.
	-- =========================================================================
	PhysicsAuthorityMode = "ClientDelegated",
	WyvernModelName = "wyvernfbx",
	VisualTemplateName = "WyvernVisualRig",
	CollisionGroupDragon = "DragonBody",
	CollisionGroupRider = "DragonRider",

	-- =========================================================================
	-- 1. CALIBRACION FISICA DEL COLISIONADOR (dimensiones reales torso Wyvern)
	-- =========================================================================
	ColliderSize = Vector3.new(5.6, 2.8, 8.4),
	ExpectedRigScale = 0.051186606288, -- escala original de wyvernfbx/Pristine requerida por Animator
	ColliderPhysicalProperties = {
		Density = 0.70,
		Friction = 0.85,
		Elasticity = 0.0,
		FrictionWeight = 1.0,
		ElasticityWeight = 1.0,
	},
	HumanoidAllowedStates = {
		Running = true,
		Freefall = true,
		Landed = true,
		Dead = true,
		Physics = true,
	},
	GroundHipHeight = 2.50, -- centro HRP en tierra = 2.50 + 1.40 = 3.90 studs (coincide con Config A)
	AirHipHeight = 0.0,
	DTRootOffsetFromHRP = Vector3.new(0, -1.2300949, 0),
	VisualRootOffsetFromHRP = Vector3.new(0, -3.1151695, 3.4006238),
	SaddleLocalOffsetFromHRP = Vector3.new(0, 5.45, -3.10),
	PromptLocalOffsetFromHRP = Vector3.new(0, 4.2, -3.10),

	-- =========================================================================
	-- 2. LOCOMOCION TERRESTRE (Humanoid Move + Orientacion visual independiente)
	-- =========================================================================
	GroundWalkSpeed = 16.0,
	GroundRunSpeed = 30.0,
	GroundSprintSpeed = 39.0,
	GroundTurnRateDeg = 75.0,
	GroundTurnSmoothing = 8.0, -- 1/s suavizado visual de giro en tierra
	GroundSlopeMaxPitchDeg = 32.0,
	GroundSlopeMaxRollDeg = 22.0,
	GroundSlopeProbeOffsets = {
		Front = Vector3.new(0, 0, -6.0),
		Back = Vector3.new(0, 0, 6.5),
		Left = Vector3.new(-3.2, 0, 0),
		Right = Vector3.new(3.2, 0, 0),
	},

	-- =========================================================================
	-- 3. ACUMULADORES DE VUELO (Base + Picada + Boost) E INERCIA
	-- =========================================================================
	CruiseSpeed = 80.0,
	MaxSpeed = 130.0,
	HoverSpeedEpsilon = 0.25,

	BaseAcceleration = 55.0,          -- aceleracion desde hover hasta MaxSpeed
	RecoveryAcceleration = 48.0,      -- aceleracion suave al retomar W desde hover
	PassiveStopDeceleration = 1.65,   -- decaimiento exponencial al soltar W (hover sin deriva)
	BrakeDecelerationRate = 3.40,     -- frenado activo con S

	-- Acumulador separado de picada (conserve inercia al nivelar si sigue con W)
	DiveStartPitchDeg = -22.0,
	DiveFullPitchDeg = -65.0,
	DiveMaxAcceleration = 115.0,
	DiveMaxCarrySpeed = 55.0,
	DiveCarryDecayRate = 0.42,        -- planeo prolongado al recuperar altura con W

	-- Acumulador separado de Boost
	BoostMaxSpeedBonus = 50.0,
	BoostAcceleration = 120.0,
	BoostDuration = 2.4,
	BoostStartDuration = 0.25,
	BoostReleaseDuration = 0.50,
	BoostCooldown = 4.0,
	BoostDecayRate = 1.15,

	-- Arrastre por alabeo pronunciado (banking drag)
	BankDragStartDeg = 18.0,
	BankDragFullDeg = 50.0,
	BankDragRate = 0.45,

	-- =========================================================================
	-- 4. GIRO AEREO, ALABEO, CABECEO Y DESPEGUE
	-- =========================================================================
	MaxTurnRoll = 35.0,
	BaseYawRate = 22.0,
	TurnYawBonus = 26.0,
	TurnResponse = 5.5,
	RollAcceleration = 6.0,
	RollReturn = 4.5,
	YawSmoothing = 6.5,
	SpeedTurnMin = 0.40,
	SpeedTurnMax = 1.15,

	MaxPitchUp = 45.0,
	MaxPitchDown = 62.0,
	PitchSmooth = 5.5,
	VerticalSpeed = 36.0,
	VerticalSmooth = 7.0,
	HoverDescentMaxPitchDeg = 16.0,
	FlightDirectionResponse = 6.0,

	TakeoffRaiseHeight = 16.0,
	TakeoffVerticalSpeed = 38.0,
	TakeoffDuration = 0.48,

	-- =========================================================================
	-- 5. ATERRIZAJE NATURAL DUAL (Referencia HTTYD calibrada para Gran Wyvern)
	-- =========================================================================
	LandingRayLength = 20.0,          -- desde centro HRP (reposo = 3.90 => detecta ~16.1 studs bajo patas)
	LandingMaxSlopeDeg = 48.0,
	LandingMaxRollDeg = 35.0,
	LandingAirborneGraceSec = 0.42,
	LandingMountGraceSec = 0.75,

	-- Rama A: Apuntar hacia abajo (-22..-62 deg, ref -25) y entrar a suelo valido
	DiveLandMinPitchDeg = -62.0,
	DiveLandMaxPitchDeg = -22.0,
	DiveLandMaxClearance = 3.2,
	DiveLandMaxSpeed = 195.0,
	DiveLandConfirmSec = 0.04,

	-- Rama B: Desacelerar cerca del suelo (velocidad baja ref 1..3.5 o descenso Ctrl moderado)
	HoverLandMaxHorizSpeed = 3.5,
	CtrlLandMaxHorizSpeed = 44.0,
	HoverLandMaxClearance = 2.0,
	HoverLandConfirmSec = 0.06,

	-- Proteccion vuelo rasante e impactos inevitables
	SkimCushionClearance = 0.85,
	ImpactMinDiveVy = -62.0,
	ImpactRecoveryDuration = 0.40,

	-- =========================================================================
	-- 6. MONTURA, ANIMACIONES PERMANENTES Y CULLING
	-- =========================================================================
	MountPromptDistance = 14.0,
	MountPromptHoldSec = 0.15,
	MountInteractionMargin = 8.0,
	RemountCooldownSec = 0.25,
	VisualMountMaxOffsetStuds = 0.90,

	Animations = {
		Idle1 = "", -- si vacio, registra ReplicatedStorage.WyvernV040.Assets.WyvernIdle1 en Studio; pegar rbxassetid:// permanente al publicar
		Idle2 = "rbxassetid://75734758471783",
		Run = "rbxassetid://100248502571220",
		FlightLoop = "rbxassetid://96071143174783",
	},
	AirVisualTransitionSec = 0.35,    -- transicion suave vuelo/tierra visual

	VisualCullHideDistance = 4000,
	VisualCullShowDistance = 3600,

	-- =========================================================================
	-- 7. SEGURIDAD Y REPLICACION (Validacion Config B en servidor)
	-- =========================================================================
	InputSendHz = 30,
	ClientSyncHz = 20,
	MaxValidAirSpeed = 235.0,
	MaxValidGroundSpeed = 54.0,
	MaxTeleportGraceStuds = 14.0,
	MaxTeleportSpeedFactor = 1.45,
	SanityViolationLimit = 4,

	SpawnPosition = Vector3.new(0, 300.0, 0),
	SpawnHeading = Vector3.new(0, 0, -1),

	-- =========================================================================
	-- 8. V042: MONTURA DINAMICA 6-DOF, ANIMACION JINETE, IK CABEZA Y COLA
	-- =========================================================================
	DynamicMountEnabled = true,
	MountAttachmentName = "Mount1_1",
	MountParentBoneName = "Cuello_1_025",
	MountFallbackBoneName = "Pecho_3_024",
	MountBoneOffset = Vector3.new(0.0, 1.62, 0.88),
	MountBoneEulerDeg = Vector3.new(57.0, 0.0, 0.0), -- compensa ejes FBX (+Y adelante, +Z dorsal) a Roblox (-Z adelante, +Y dorsal)
	MountMaxDistanceFromHRPSecurity = 10.0,         -- guardia antideformacion/anti-NaN (reemplaza el tope artificial 0.90 st)
	RiderMountedAnimationId = "",                     -- si vacio, registra WyvernPlayerMounted local en Studio; pegar rbxassetid:// permanente al publicar
	RiderMountedFadeSec = 0.16,

	HeadIKEnabled = true,
	HeadIKChainRoot = "Cuello_2_026",
	HeadIKEndEffector = "Cabeza_028",
	HeadIKEndEffectorOffsetDeg = Vector3.new(112.0, 0.0, 0.0),
	HeadIKWeightIdle = 0.28,       -- moderado: preserva los giros amplios organicos de Idle2
	HeadIKWeightRun = 0.48,
	HeadIKWeightFlight = 0.72,
	HeadIKWeightHover = 0.65,
	HeadIKWeightDiving = 0.28,
	HeadIKWeightBoost = 0.35,
	HeadIKWeightUnmounted = 0.32,
	HeadIKWeightSmoothSpeed = 6.0,
	HeadIKUnmountedRange = 45.0,
	HeadIKSpringSpeed = 5.5,       -- CFrameSpring (omega rad/s)
	HeadIKSpringDamper = 0.92,
	HeadIKMaxYawDeg = 68.0,
	HeadIKMaxPitchUpDeg = 35.0,
	HeadIKMaxPitchDownDeg = 42.0,
	HeadIKCameraBackAngleDeg = 42.0,
	HeadIKLookDistance = 30.0,

	TailProceduralEnabled = true,
	TailGroundYawMaxDeg = 18.0,
	TailGroundPitchMaxDeg = 6.0,
	TailAirYawMaxDeg = 26.0,
	TailAirPitchMaxDeg = 14.0,
	TailHoverMinSpeed = 12.0,
	TailSpringSpeed = 9.0,
	TailSpringDamper = 0.95,

	-- =========================================================================
	-- 9. V043: AMBIENT IDLE BLENDING (Idle1 base + Idle2 ambiental) E IK DINAMICO
	-- =========================================================================
	AmbientIdleEnabled = true,
	AmbientIdleMinIntervalSec = 30.0,
	AmbientIdleMaxIntervalSec = 60.0,
	AmbientIdleMountedEnabled = true,
	AmbientIdleMountedIntervalMultiplier = 1.6, -- prioriza Idle2 ambiental desmontado espaciandolo cuando va montado
	AmbientIdlePreFadeSec = 0.45,               -- atenua IK progresivamente antes de iniciar Idle2
	AmbientIdleEnterFadeSec = 0.50,
	AmbientIdleExitFadeSec = 0.55,
	AmbientIdleInterruptFadeSec = 0.22,

	HeadIKWeightIdle1Mounted = 0.56,
	HeadIKWeightIdle1Unmounted = 0.62,
	HeadIKWeightIdle2SuppressionFactor = 0.10,
	TailIdleMotionScale = 0.65,
	TailIdle2SuppressionFactor = 0.20,
}

return WyvernV040Config
