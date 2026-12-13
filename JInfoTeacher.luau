--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Teams = game:GetService("Teams")
local RunService = game:GetService("RunService")

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui") :: PlayerGui
local currentScript: Instance? = script

local SCREEN_GUI_NAME = "MorphCharacterTrackerGui"
local RENDER_STEP_NAME = "MorphCharacterTrackerRender"
local GLOBAL_CLEANUP_KEY = "__MorphCharacterTrackerCleanup__"
local SYSTEM_ATTRIBUTE_KEY = "MorphCharacterTrackerSystem"
local SCRIPT_MARKER_NAME = "MorphCharacterTrackerScript"

local TEACHERS_FOLDER_NAME = "Teachers"
local ALICES_FOLDER_NAME = "Alices"
local DEBRIS_FOLDER_NAME = "Debris"
local TEACHERS_TEAM_NAME = "Teachers"

local TEACHER_STATS_PATH: { string } = { "Shared", "TeacherStats" }

local SYNC_OUTLINE_GUI_NAME = "LockerRainbowOutlineGui"
local SYNC_FOCUS_GUI_NAME = "LockerCameraFocusGui"
local SYNC_HOLD_GUI_NAME = "LockerHoldHudGui"
local SYNC_PHASE_ATTRIBUTE = "SwipePhase"
local SYNC_BEACON_NAME = "_PhaseSyncBeacon"
local SYNC_BEACON_DIAG_NAME = "BeaconEdge_3"
local SYNC_BEACON_MIN_X = 2
local SYNC_BEACON_MIN_Y = 2
local SYNC_BEACON_SPAN = 20
local SYNC_BEACON_THICKNESS = 2

local PATH_MISS_CIRCLE: { string } = { "Weapon", "LeftThingg", "Pencil" }
local PATH_MISS_BLOOMIE: { string } = { "Weapon", "bloom" }
local PATH_MISS_THAVEL: { string } = { "RightMain", "FingersPack" }
local PATH_ALICE_PHASE_2: { string } = { "Head", "NewHair" }
local PATH_ALICE: { string } = { "AliceArmRework?", "LeftHando" }

type AnimState = "PopIn" | "Active" | "PopOut"

local CONFIG = {
	GradientMode = "Custom",
	CustomGradientColors = {
		Color3.fromRGB(213, 45, 0),
		Color3.fromRGB(239, 118, 39),
		Color3.fromRGB(255, 154, 86),
		Color3.fromRGB(255, 255, 255),
		Color3.fromRGB(209, 98, 164),
		Color3.fromRGB(181, 86, 144),
		Color3.fromRGB(163, 2, 98),
	},
	DisplayOrder = 110,
	RainbowSwipeSpeed = 0.45,
	HorizontalRainbowCycles = 0.85,
	VerticalRainbowCycles = 0.65,
	GradientKeypointCount = 16,
	TextFont = Enum.Font.GothamBold,
	MorphNameColor = Color3.fromRGB(255, 255, 255),
	DisplayNameColor = Color3.fromRGB(212, 212, 222),
	HealthTextColor = Color3.fromRGB(255, 255, 255),
	MorphNameTextSize = 14,
	DisplayNameTextSize = 11,
	HealthTextSize = 12,
	PanelBackgroundColor = Color3.fromRGB(0, 0, 0),
	PanelBackgroundTransparency = 0.40,
	PanelCornerRadiusPx = 8,
	PanelWidthPx = 252,
	PanelHeightPx = 64,
	PortraitSizePx = 48,
	PortraitBackgroundColor = Color3.fromRGB(16, 16, 20),
	PortraitBackgroundTransparency = 0.35,
	PortraitCornerRadiusPx = 6,
	PortraitCaptureRadiusStuds = 6.5,
	PortraitCameraFov = 38,
	TrackBackgroundColor = Color3.fromRGB(24, 24, 28),
	TrackBackgroundTransparency = 0.35,
	TrackHeightPx = 8,
	TrackCornerRadiusPx = 4,
	HeadVerticalOffsetStuds = 1.55,
	NearClipZ = 0.25,
	MinDistanceScale = 0.72,
	MaxDistanceScale = 1.0,
	ScaleStartDistanceStuds = 24,
	ScaleEndDistanceStuds = 160,
	PopInDuration = 0.30,
	PopInOvershoot = 1.45,
	PopOutDuration = 0.32,
	PopOutOvershoot = 2.0,
	PopOutFadeStart = 0.35,
	HealthBarLerpSpeed = 14,
	PositionLerpSpeed = 24,
	AlphaLerpSpeed = 14,
	ScaleLerpSpeed = 12,
	ScanIntervalSeconds = 0.25,
	PortraitRefreshSeconds = 3.0,
}

type TeacherInfoSpec = {
	RoleId: string,
	InfoName: string,
	MorphName: string,
	IsAlice: boolean,
	PartPath: { string },
	Health: number?,
	WalkSpeed: number?,
	RunSpeed: number?,
	Ammo: number?,
	Stamina: { [string]: number },
	AbilityNames: { [string]: boolean },
	UniqueAbilityNames: { [string]: boolean },
	LoadedFromModule: boolean,
}

type MorphMatchInfo = {
	RoleId: string,
	MorphName: string,
	Player: Player,
	DisplayName: string,
	CharacterModel: Instance,
}

type MorphCardVisual = {
	RootFrame: Frame,
	PanelScale: UIScale,
	PortraitFrame: ViewportFrame,
	PortraitWorld: WorldModel,
	PortraitCamera: Camera,
	MorphNameLabel: TextLabel,
	DisplayNameLabel: TextLabel,
	HealthLabel: TextLabel,
	BarTrack: Frame,
	BarFill: Frame,
	BarGradient: UIGradient,
}

type TrackedMorphEntry = {
	CharacterModel: Instance,
	Player: Player,
	RoleId: string,
	MorphName: string,
	DisplayName: string,
	Card: MorphCardVisual,
	AnimState: AnimState,
	AnimProgress: number,
	CurrentPopScale: number,
	CurrentVisibleAlpha: number,
	CurrentHealthRatio: number,
	LastHealth: number,
	LastMaxHealth: number,
	LastAnchorPos: Vector3?,
	SmoothedScreenPos: Vector2?,
	LastPortraitRefreshTime: number,
	PortraitPartCount: number,
}

local State = {
	ScreenGui = nil :: ScreenGui?,
	TrackedEntries = {} :: { [Instance]: TrackedMorphEntry },
	Specs = {} :: { TeacherInfoSpec },
	SpecsLoadedAllFromModules = false,
	SwipePhase = 0,
	ScanAccumulator = 0,
	WorkspaceChildAddedConn = nil :: RBXScriptConnection?,
	WorkspaceChildRemovedConn = nil :: RBXScriptConnection?,
	TeachersDescAddedConn = nil :: RBXScriptConnection?,
	TeachersDescRemovingConn = nil :: RBXScriptConnection?,
	AlicesDescAddedConn = nil :: RBXScriptConnection?,
	AlicesDescRemovingConn = nil :: RBXScriptConnection?,
	DebrisDescAddedConn = nil :: RBXScriptConnection?,
	DebrisDescRemovingConn = nil :: RBXScriptConnection?,
	DestroyingConn = nil :: RBXScriptConnection?,
	IsRunning = false,
}

local function cleanupOwnDuplicates()
	local globalTable = _G :: { [string]: any }
	local oldGlobalCleanup = globalTable[GLOBAL_CLEANUP_KEY]
	if type(oldGlobalCleanup) == "function" then
		pcall(oldGlobalCleanup)
		globalTable[GLOBAL_CLEANUP_KEY] = nil
	end

	local sharedTable = shared :: { [string]: any }
	local oldSharedCleanup = sharedTable[GLOBAL_CLEANUP_KEY]
	if type(oldSharedCleanup) == "function" then
		pcall(oldSharedCleanup)
		sharedTable[GLOBAL_CLEANUP_KEY] = nil
	end

	pcall(function()
		RunService:UnbindFromRenderStep(RENDER_STEP_NAME)
	end)

	local playerGuiChildren = playerGui:GetChildren()
	for index = 1, #playerGuiChildren do
		local guiChild = playerGuiChildren[index]
		if
			guiChild.Name == SCREEN_GUI_NAME
			or guiChild:GetAttribute(SYSTEM_ATTRIBUTE_KEY) == true
		then
			pcall(function()
				guiChild:Destroy()
			end)
		end
	end

	local coreGuiSuccess, coreGui = pcall(function()
		return game:GetService("CoreGui")
	end)
	if coreGuiSuccess and coreGui then
		pcall(function()
			local coreChildren = coreGui:GetChildren()
			for index = 1, #coreChildren do
				local guiChild = coreChildren[index]
				if
					guiChild.Name == SCREEN_GUI_NAME
					or guiChild:GetAttribute(SYSTEM_ATTRIBUTE_KEY) == true
				then
					pcall(function()
						guiChild:Destroy()
					end)
				end
			end
		end)
	end

	if currentScript then
		pcall(function()
			currentScript:SetAttribute(SYSTEM_ATTRIBUTE_KEY, true)
		end)
		local scriptParent = currentScript.Parent
		if scriptParent then
			local parentChildren = scriptParent:GetChildren()
			for index = 1, #parentChildren do
				local sibling = parentChildren[index]
				if sibling ~= currentScript and sibling:IsA("LuaSourceContainer") then
					if
						sibling.Name == SCRIPT_MARKER_NAME
						or sibling:GetAttribute(SYSTEM_ATTRIBUTE_KEY) == true
					then
						pcall(function()
							sibling:Destroy()
						end)
					end
				end
			end
		end
	end
end

local function dampFactor(speed: number, deltaTime: number): number
	if deltaTime <= 0 then
		return 0
	end
	return 1 - math.exp(-speed * deltaTime)
end

local function smoothStep(t: number): number
	local x = math.clamp(t, 0, 1)
	return x * x * (3 - 2 * x)
end

local function easeOutBack(t: number, overshoot: number): number
	local x = math.clamp(t, 0, 1)
	local c1 = overshoot
	local c3 = c1 + 1
	local p = x - 1
	return 1 + c3 * p * p * p + c1 * p * p
end

local function easeInBack(t: number, overshoot: number): number
	local x = math.clamp(t, 0, 1)
	local c1 = overshoot
	local c3 = c1 + 1
	return c3 * x * x * x - c1 * x * x
end

local function findInstanceByPath(root: Instance?, pathSegments: { string }): Instance?
	local current: Instance? = root
	for index = 1, #pathSegments do
		if current == nil then
			return nil
		end
		current = current:FindFirstChild(pathSegments[index])
	end
	return current
end

local function hasChildPath(root: Instance?, pathSegments: { string }): boolean
	return findInstanceByPath(root, pathSegments) ~= nil
end

local function numbersMatch(a: number, b: number, tolerance: number): boolean
	if a ~= a or b ~= b then
		return false
	end
	if a == math.huge or b == math.huge then
		return a == b
	end
	return math.abs(a - b) <= tolerance
end

local function addAbilityToken(targetSet: { [string]: boolean }, rawName: string)
	if rawName ~= "" then
		targetSet[string.lower(rawName)] = true
	end
end

local function makeDefaultSpecs(): { TeacherInfoSpec }
	local specs: { TeacherInfoSpec } = {
		{
			RoleId = "MissCircle",
			InfoName = "CircleInfo",
			MorphName = "Miss Circle",
			IsAlice = false,
			PartPath = PATH_MISS_CIRCLE,
			Health = 600,
			WalkSpeed = 4,
			RunSpeed = 28.25,
			Ammo = nil,
			Stamina = {
				maxstamina = 110,
				staminadraintick = 0.15,
				staminadrainpertick = 0.75,
				staminaregentick = 0.1,
				staminaregenpertick = 1.75,
				regendelaytime = 0.3,
				staminaonkill = 10,
			},
			AbilityNames = {
				enrage = true,
				attack = true,
				lunge = true,
			},
			UniqueAbilityNames = {},
			LoadedFromModule = false,
		},
		{
			RoleId = "MissBloomie",
			InfoName = "BloomieInfo",
			MorphName = "Miss Bloomie",
			IsAlice = false,
			PartPath = PATH_MISS_BLOOMIE,
			Health = 600,
			WalkSpeed = 4,
			RunSpeed = 28.75,
			Ammo = 8,
			Stamina = {
				maxstamina = 110,
				staminadraintick = 0.15,
				staminadrainpertick = 0.75,
				staminaregentick = 0.1,
				staminaregenpertick = 1.75,
				regendelaytime = 0.3,
				staminaonkill = 10,
			},
			AbilityNames = {
				aim = true,
				reload = true,
				chemistry = true,
				attack = true,
			},
			UniqueAbilityNames = {},
			LoadedFromModule = false,
		},
		{
			RoleId = "MissThavel",
			InfoName = "ThavelInfo",
			MorphName = "Miss Thavel",
			IsAlice = false,
			PartPath = PATH_MISS_THAVEL,
			Health = 600,
			WalkSpeed = 6,
			RunSpeed = 29.75,
			Ammo = nil,
			Stamina = {
				maxstamina = 110,
				staminadraintick = 0.15,
				staminadrainpertick = 0.85,
				staminaregentick = 0.1,
				staminaregenpertick = 1.75,
				regendelaytime = 0.3,
				staminaonkill = 10,
			},
			AbilityNames = {
				pounce = true,
				instincts = true,
				attack = true,
			},
			UniqueAbilityNames = {},
			LoadedFromModule = false,
		},
		{
			RoleId = "AlicePhase2",
			InfoName = "AlicePhase2Info",
			MorphName = "Alice",
			IsAlice = true,
			PartPath = PATH_ALICE_PHASE_2,
			Health = math.huge,
			WalkSpeed = 16,
			RunSpeed = 37.5,
			Ammo = nil,
			Stamina = {
				maxstamina = math.huge,
				staminadraintick = 0.2,
				staminadrainpertick = 0,
				staminaregentick = 0.15,
				staminaregenpertick = 1.25,
				regendelaytime = 0.35,
				staminaonkill = 10,
			},
			AbilityNames = {
				attack = true,
				esp = true,
				scopophobia = true,
				tentacles = true,
				chapodiphobia = true,
				spidercrawl = true,
				arachnophobia = true,
				spikes = true,
				aichmophobia = true,
			},
			UniqueAbilityNames = {},
			LoadedFromModule = false,
		},
		{
			RoleId = "Alice",
			InfoName = "AliceInfo",
			MorphName = "Alice",
			IsAlice = true,
			PartPath = PATH_ALICE,
			Health = 1200,
			WalkSpeed = 12,
			RunSpeed = 32,
			Ammo = nil,
			Stamina = {
				maxstamina = 105,
				staminadraintick = 0.15,
				staminadrainpertick = 1,
				staminaregentick = 0.1,
				staminaregenpertick = 1.5,
				regendelaytime = 0.3,
				staminaonkill = 10,
			},
			AbilityNames = {
				grab = true,
				throw = true,
				ripapart = true,
				["rip & tear"] = true,
				teleport = true,
				spikes = true,
				["spike trail"] = true,
				spikebloom = true,
				["spike bloom"] = true,
				retreat = true,
				attack = true,
			},
			UniqueAbilityNames = {},
			LoadedFromModule = false,
		},
	}

	return specs
end

local function rebuildUniqueAbilityIndex(specs: { TeacherInfoSpec })
	local counts: { [string]: number } = {}
	for i = 1, #specs do
		for abilityKey in pairs(specs[i].AbilityNames) do
			counts[abilityKey] = (counts[abilityKey] or 0) + 1
		end
	end

	for i = 1, #specs do
		local spec = specs[i]
		table.clear(spec.UniqueAbilityNames)
		for abilityKey in pairs(spec.AbilityNames) do
			if counts[abilityKey] == 1 then
				spec.UniqueAbilityNames[abilityKey] = true
			end
		end
	end
end

local function applyModuleDataToSpec(spec: TeacherInfoSpec, modData: { [any]: any })
	if type(modData.Health) == "number" then
		spec.Health = modData.Health
	end
	if type(modData.WalkSpeed) == "number" then
		spec.WalkSpeed = modData.WalkSpeed
	end
	if type(modData.RunSpeed) == "number" then
		spec.RunSpeed = modData.RunSpeed
	end
	if type(modData.Ammo) == "number" then
		spec.Ammo = modData.Ammo
	end

	if type(modData.Stamina) == "table" then
		table.clear(spec.Stamina)
		for k, v in pairs(modData.Stamina) do
			if type(k) == "string" and type(v) == "number" then
				spec.Stamina[string.lower(k)] = v
			end
		end
	end

	if type(modData.Movesets) == "table" then
		table.clear(spec.AbilityNames)
		for moveKey, moveDef in pairs(modData.Movesets) do
			if type(moveKey) == "string" then
				addAbilityToken(spec.AbilityNames, moveKey)
			end
			if type(moveDef) == "table" and type(moveDef.Name) == "string" then
				addAbilityToken(spec.AbilityNames, moveDef.Name)
			end
		end
	end

	spec.LoadedFromModule = true
end

local function ensureTeacherStatsSpecs(): { TeacherInfoSpec }
	if #State.Specs == 0 then
		State.Specs = makeDefaultSpecs()
		rebuildUniqueAbilityIndex(State.Specs)
	end

	if State.SpecsLoadedAllFromModules then
		return State.Specs
	end

	local statsFolder = findInstanceByPath(ReplicatedStorage, TEACHER_STATS_PATH)
	if not statsFolder then
		return State.Specs
	end

	local allLoaded = true
	local anyUpdated = false

	for i = 1, #State.Specs do
		local spec = State.Specs[i]
		if not spec.LoadedFromModule then
			local infoObj = statsFolder:FindFirstChild(spec.InfoName)
			if infoObj and infoObj:IsA("ModuleScript") then
				local ok, modData = pcall(function()
					return (require :: any)(infoObj)
				end)
				if ok and type(modData) == "table" then
					applyModuleDataToSpec(spec, modData)
					anyUpdated = true
				else
					allLoaded = false
				end
			else
				allLoaded = false
			end
		end
	end

	if anyUpdated then
		rebuildUniqueAbilityIndex(State.Specs)
	end
	State.SpecsLoadedAllFromModules = allLoaded
	return State.Specs
end

local function resolvePlayerForCharacterModel(characterModel: Instance): Player?
	if characterModel:IsA("Model") then
		local directPlayer = Players:GetPlayerFromCharacter(characterModel)
		if directPlayer then
			return directPlayer
		end
	end

	local byName = Players:FindFirstChild(characterModel.Name)
	if byName and byName:IsA("Player") then
		return byName
	end

	local allPlayers = Players:GetPlayers()
	for index = 1, #allPlayers do
		local candidate = allPlayers[index]
		if candidate.Character == characterModel then
			return candidate
		end
	end

	return nil
end

local function isPlayerInTeachersTeam(player: Player): boolean
	local teachersTeam = Teams:FindFirstChild(TEACHERS_TEAM_NAME)
	if teachersTeam and teachersTeam:IsA("Team") then
		return player.Team == teachersTeam
	end
	return false
end

local function findDebrisEntryForCharacter(characterModel: Instance, player: Player?): Instance?
	local debrisFolder = workspace:FindFirstChild(DEBRIS_FOLDER_NAME)
	if not debrisFolder then
		return nil
	end

	local direct = debrisFolder:FindFirstChild(characterModel.Name)
	if direct then
		return direct
	end

	if player and player.Name ~= characterModel.Name then
		local byPlayerName = debrisFolder:FindFirstChild(player.Name)
		if byPlayerName then
			return byPlayerName
		end
	end

	return nil
end

local function findLiveHumanoid(characterModel: Instance): Humanoid?
	local humanoid = characterModel:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		humanoid = characterModel:FindFirstChildWhichIsA("Humanoid", true)
	end
	return humanoid
end

local function readHumanoidStaminaStats(humanoid: Humanoid?): { [string]: number }?
	if not humanoid then
		return nil
	end

	local staminaObj = humanoid:FindFirstChild("StaminaStats")
	if not staminaObj then
		return nil
	end

	local collected: { [string]: number } = {}
	local hasAny = false

	for attrName, attrVal in pairs(staminaObj:GetAttributes()) do
		if type(attrVal) == "number" then
			collected[string.lower(attrName)] = attrVal
			hasAny = true
		end
	end

	for _, child in ipairs(staminaObj:GetChildren()) do
		if child:IsA("NumberValue") or child:IsA("IntValue") then
			collected[string.lower(child.Name)] = child.Value
			hasAny = true
		end
	end

	if not hasAny then
		return nil
	end
	return collected
end

local function readPlayerAbilitiesFromGameUI(player: Player): { [string]: boolean }?
	local pGui: Instance? = player:FindFirstChild("PlayerGui")
	if pGui == nil and player == localPlayer then
		pGui = playerGui
	end
	if not pGui then
		return nil
	end

	local gameUI = pGui:FindFirstChild("GameUI")
	if not gameUI then
		return nil
	end

	local abilitiesList = gameUI:FindFirstChild("AbilitiesList")
		or gameUI:FindFirstChild("AbilitiesList", true)
	if not abilitiesList then
		return nil
	end

	local found: { [string]: boolean } = {}
	local hasAny = false

	for _, child in ipairs(abilitiesList:GetChildren()) do
		if not child:IsA("UILayout") and not child:IsA("UIPadding") and not child:IsA("UIConstraint") then
			addAbilityToken(found, child.Name)
			hasAny = true

			local nameAttr = child:GetAttribute("Name")
			if type(nameAttr) == "string" and nameAttr ~= "" then
				addAbilityToken(found, nameAttr)
			end
		end
	end

	if not hasAny then
		return nil
	end
	return found
end

local function readLiveAmmo(characterModel: Instance, humanoid: Humanoid?, debrisEntry: Instance?): number?
	local containers: { Instance } = { characterModel }
	if humanoid then
		table.insert(containers, humanoid)
	end
	if debrisEntry then
		table.insert(containers, debrisEntry)
		local weaponObj = debrisEntry:FindFirstChild("Weapon")
		if weaponObj then
			table.insert(containers, weaponObj)
		end
	end

	for i = 1, #containers do
		local container = containers[i]
		local ammoAttr = container:GetAttribute("Ammo") or container:GetAttribute("MaxAmmo")
		if type(ammoAttr) == "number" then
			return ammoAttr
		end
		local ammoVal = container:FindFirstChild("Ammo") or container:FindFirstChild("MaxAmmo")
		if ammoVal and (ammoVal:IsA("NumberValue") or ammoVal:IsA("IntValue")) then
			return ammoVal.Value
		end
	end

	return nil
end

local function matchCharacterToSpec(
	characterModel: Instance,
	player: Player,
	isAliceFolder: boolean
): TeacherInfoSpec?
	local specs = ensureTeacherStatsSpecs()
	local humanoid = findLiveHumanoid(characterModel)
	local staminaStats = readHumanoidStaminaStats(humanoid)
	local abilities = readPlayerAbilitiesFromGameUI(player)
	local debrisEntry = findDebrisEntryForCharacter(characterModel, player)
	local liveAmmo = readLiveAmmo(characterModel, humanoid, debrisEntry)

	local bestSpec: TeacherInfoSpec? = nil
	local bestScore = 0

	for i = 1, #specs do
		local spec = specs[i]
		if spec.IsAlice == isAliceFolder then
			local score = 0
			local hasConcreteMatch = false

			-- 1) ตรวจชื่อความสามารถใน PlayerGui.GameUI.AbilitiesList เทียบกับ Movesets ในไฟล์ Info
			if abilities then
				local uniqueHits = 0
				for abilityKey in pairs(abilities) do
					if spec.UniqueAbilityNames[abilityKey] then
						uniqueHits += 1
					end
				end
				if uniqueHits > 0 then
					score += uniqueHits * 120
					hasConcreteMatch = true
				end
			end

			-- 2) ตรวจพาร์ทเฉพาะตัวในโมเดลและใน workspace.Debris.<ชื่อ>
			if hasChildPath(characterModel, spec.PartPath) or hasChildPath(debrisEntry, spec.PartPath) then
				score += 80
				hasConcreteMatch = true
			end

			-- 3) ตรวจ Humanoid.StaminaStats เทียบกับตาราง Stamina ในไฟล์ Info
			if staminaStats then
				local staminaMatches = 0
				local staminaMismatches = 0
				for statKey, expectedVal in pairs(spec.Stamina) do
					local liveVal = staminaStats[statKey]
					if liveVal ~= nil then
						if numbersMatch(liveVal, expectedVal, 0.02) then
							staminaMatches += 1
						else
							staminaMismatches += 1
						end
					end
				end

				if staminaMatches > 0 then
					score += staminaMatches * 10 - staminaMismatches * 45
					if staminaMismatches == 0 then
						hasConcreteMatch = true
					end
				end
			end

			-- 4) ตรวจ Health / Speed / Ammo เทียบกับไฟล์ Info
			if humanoid then
				if spec.Health ~= nil then
					if numbersMatch(humanoid.MaxHealth, spec.Health, 1.0) then
						score += 12
					else
						score -= 20
					end
				end

				local liveWalk = humanoid.WalkSpeed
				if
					(spec.WalkSpeed ~= nil and numbersMatch(liveWalk, spec.WalkSpeed, 0.5))
					or (spec.RunSpeed ~= nil and numbersMatch(liveWalk, spec.RunSpeed, 0.5))
				then
					score += 15
				end
			end

			if spec.Ammo ~= nil and liveAmmo ~= nil then
				if numbersMatch(liveAmmo, spec.Ammo, 1.0) then
					score += 35
					hasConcreteMatch = true
				end
			end

			if hasConcreteMatch and score > bestScore then
				bestScore = score
				bestSpec = spec
			end
		end
	end

	return bestSpec
end

local function detectMorphOnTeacherModel(characterModel: Instance): MorphMatchInfo?
	local player = resolvePlayerForCharacterModel(characterModel)
	if not player then
		return nil
	end

	if not isPlayerInTeachersTeam(player) then
		return nil
	end

	local spec = matchCharacterToSpec(characterModel, player, false)
	if not spec then
		return nil
	end

	local displayName = if player.DisplayName ~= "" then player.DisplayName else player.Name
	return {
		RoleId = spec.RoleId,
		MorphName = spec.MorphName,
		Player = player,
		DisplayName = displayName,
		CharacterModel = characterModel,
	}
end

local function detectMorphOnAliceModel(characterModel: Instance): MorphMatchInfo?
	local player = resolvePlayerForCharacterModel(characterModel)
	if not player then
		return nil
	end

	local spec = matchCharacterToSpec(characterModel, player, true)
	if not spec then
		return nil
	end

	local displayName = if player.DisplayName ~= "" then player.DisplayName else player.Name
	return {
		RoleId = spec.RoleId,
		MorphName = spec.MorphName,
		Player = player,
		DisplayName = displayName,
		CharacterModel = characterModel,
	}
end

local function findCharacterHeadPart(characterModel: Instance): BasePart?
	local headObj = characterModel:FindFirstChild("Head")
	if headObj then
		if headObj:IsA("BasePart") then
			return headObj
		end
		local nestedPart = headObj:FindFirstChildWhichIsA("BasePart", true)
		if nestedPart then
			return nestedPart
		end
	end

	local hrp = characterModel:FindFirstChild("HumanoidRootPart")
	if hrp and hrp:IsA("BasePart") then
		return hrp
	end

	if characterModel:IsA("Model") and characterModel.PrimaryPart then
		return characterModel.PrimaryPart
	end

	if characterModel:IsA("BasePart") then
		return characterModel
	end

	return characterModel:FindFirstChildWhichIsA("BasePart", true)
end

local function computeHeadAnchorWorldPosition(characterModel: Instance): Vector3?
	local headPart = findCharacterHeadPart(characterModel)
	if headPart then
		return headPart.Position + Vector3.new(0, headPart.Size.Y * 0.5 + CONFIG.HeadVerticalOffsetStuds, 0)
	end

	if characterModel:IsA("Model") then
		local success, boxCF, boxSize = pcall(function()
			return characterModel:GetBoundingBox()
		end)
		if success and boxCF and boxSize then
			return boxCF.Position + Vector3.new(0, boxSize.Y * 0.5 + CONFIG.HeadVerticalOffsetStuds, 0)
		end
	end

	return nil
end

local function readCharacterHealth(characterModel: Instance): (number, number)
	local humanoid = findLiveHumanoid(characterModel)
	if humanoid then
		local maxHealth = humanoid.MaxHealth
		if maxHealth == math.huge or maxHealth ~= maxHealth then
			return math.huge, math.huge
		end
		local safeMax = math.max(maxHealth, 1)
		local health = math.clamp(humanoid.Health, 0, safeMax)
		return health, safeMax
	end

	return 100, 100
end

local function computeHealthRatio(health: number, maxHealth: number): number
	if maxHealth == math.huge or health == math.huge then
		return if health > 0 then 1 else 0
	end
	return math.clamp(health / math.max(maxHealth, 1), 0, 1)
end

local function formatHealthText(health: number, maxHealth: number): string
	if maxHealth == math.huge or health == math.huge then
		return "INF/INF"
	end
	return string.format(
		"%d/%d",
		math.floor(health + 0.5),
		math.floor(maxHealth + 0.5)
	)
end

local function findGuiByName(guiName: string): ScreenGui?
	local foundGui = playerGui:FindFirstChild(guiName)
	if foundGui and foundGui:IsA("ScreenGui") then
		return foundGui
	end

	local coreGuiSuccess, coreGui = pcall(function()
		return game:GetService("CoreGui")
	end)
	if coreGuiSuccess and coreGui then
		local foundSuccess, coreFoundGui = pcall(function()
			return coreGui:FindFirstChild(guiName)
		end)
		if foundSuccess and coreFoundGui and coreFoundGui:IsA("ScreenGui") then
			return coreFoundGui
		end
	end

	return nil
end

local function decodePhaseFromBeacon(outlineGui: ScreenGui): number?
	local beaconFolder = outlineGui:FindFirstChild(SYNC_BEACON_NAME)
	if not beaconFolder then
		return nil
	end

	local diagFrame = beaconFolder:FindFirstChild(SYNC_BEACON_DIAG_NAME)
	if not diagFrame or not diagFrame:IsA("Frame") then
		return nil
	end

	local diagGradient = diagFrame:FindFirstChildOfClass("UIGradient")
	if not diagGradient then
		return nil
	end

	local keypoints = diagGradient.Color.Keypoints
	if #keypoints == 0 then
		return nil
	end

	local hueStart, saturation, value = keypoints[1].Value:ToHSV()
	if saturation < 0.5 or value < 0.5 then
		return nil
	end

	local halfSpan = SYNC_BEACON_SPAN * 0.5
	local midX = SYNC_BEACON_MIN_X + halfSpan
	local midY = SYNC_BEACON_MIN_Y + halfSpan
	local diagLength = SYNC_BEACON_SPAN * math.sqrt(2)
	local diagHalfTotal = (diagLength + SYNC_BEACON_THICKNESS) * 0.5
	local diagRad = math.rad(45)
	local diagUx = math.cos(diagRad)
	local diagUy = math.sin(diagRad)
	local startX = midX - diagUx * diagHalfTotal
	local startY = midY - diagUy * diagHalfTotal
	local normStartX = (startX - SYNC_BEACON_MIN_X) / SYNC_BEACON_SPAN
	local normStartY = (startY - SYNC_BEACON_MIN_Y) / SYNC_BEACON_SPAN

	local recoveredPhase = (
		normStartX * CONFIG.HorizontalRainbowCycles
		+ normStartY * CONFIG.VerticalRainbowCycles
		- hueStart
	) % 1
	if recoveredPhase < 0 then
		recoveredPhase += 1
	elseif recoveredPhase >= 1 then
		recoveredPhase -= 1
	end

	return recoveredPhase
end

local function syncPhaseFromOtherScripts(): number
	local outlineGui = findGuiByName(SYNC_OUTLINE_GUI_NAME)
	if outlineGui then
		local attrPhase = outlineGui:GetAttribute(SYNC_PHASE_ATTRIBUTE)
		if type(attrPhase) == "number" then
			local wrapped = attrPhase % 1
			if wrapped < 0 then
				wrapped += 1
			elseif wrapped >= 1 then
				wrapped -= 1
			end
			State.SwipePhase = wrapped
			return wrapped
		end
	end

	local focusGui = findGuiByName(SYNC_FOCUS_GUI_NAME)
	if focusGui then
		local focusPhase = focusGui:GetAttribute(SYNC_PHASE_ATTRIBUTE)
		if type(focusPhase) == "number" then
			local wrapped = focusPhase % 1
			if wrapped < 0 then
				wrapped += 1
			elseif wrapped >= 1 then
				wrapped -= 1
			end
			State.SwipePhase = wrapped
			return wrapped
		end
	end

	local holdGui = findGuiByName(SYNC_HOLD_GUI_NAME)
	if holdGui then
		local holdPhase = holdGui:GetAttribute(SYNC_PHASE_ATTRIBUTE)
		if type(holdPhase) == "number" then
			local wrapped = holdPhase % 1
			if wrapped < 0 then
				wrapped += 1
			elseif wrapped >= 1 then
				wrapped -= 1
			end
			State.SwipePhase = wrapped
			return wrapped
		end
	end

	if outlineGui then
		local decodedPhase = decodePhaseFromBeacon(outlineGui)
		if decodedPhase ~= nil then
			State.SwipePhase = decodedPhase
			return decodedPhase
		end
	end

	local clockPhase = (os.clock() * CONFIG.RainbowSwipeSpeed) % 1
	if clockPhase < 0 then
		clockPhase += 1
	elseif clockPhase >= 1 then
		clockPhase -= 1
	end
	State.SwipePhase = clockPhase
	return clockPhase
end

local function sampleGradientColor(t: number): Color3
	local wrapped = t % 1
	if wrapped < 0 then
		wrapped += 1
	elseif wrapped >= 1 then
		wrapped -= 1
	end

	if CONFIG.GradientMode == "Custom" then
		local colors = CONFIG.CustomGradientColors
		local colorCount = #colors
		if colorCount == 0 then
			return Color3.new(1, 1, 1)
		elseif colorCount == 1 then
			return colors[1]
		end

		local scaled = wrapped * colorCount
		local floorIndex = math.floor(scaled)
		local indexA = floorIndex + 1
		local indexB = (indexA % colorCount) + 1
		local alpha = scaled - floorIndex
		return colors[indexA]:Lerp(colors[indexB], alpha)
	end

	return Color3.fromHSV(wrapped, 1, 1)
end

local function buildBarColorSequence(swipePhase: number, barRatio: number): ColorSequence
	local sampleCount = CONFIG.GradientKeypointCount
	local invDivisor = 1 / (sampleCount - 1)
	local effectiveBarRatio = math.clamp(barRatio, 0.01, 1)
	local keypoints: { ColorSequenceKeypoint } = table.create(sampleCount)

	for stepIndex = 1, sampleCount do
		local u = (stepIndex - 1) * invDivisor
		local trackU = u * effectiveBarRatio
		local phase = (
			trackU * CONFIG.HorizontalRainbowCycles
			+ 0.5 * CONFIG.VerticalRainbowCycles
			- swipePhase
		) % 1
		if phase < 0 then
			phase += 1
		elseif phase >= 1 then
			phase -= 1
		end
		keypoints[stepIndex] = ColorSequenceKeypoint.new(u, sampleGradientColor(phase))
	end

	return ColorSequence.new(keypoints)
end

local function fadeTransparency(baseTransparency: number, alpha: number): number
	return math.clamp(1 - (1 - baseTransparency) * alpha, 0, 1)
end

local function ensureScreenGui(): ScreenGui
	local existing = State.ScreenGui
	if existing and existing.Parent == playerGui then
		return existing
	end

	local stray = playerGui:FindFirstChild(SCREEN_GUI_NAME)
	if stray then
		pcall(function()
			stray:Destroy()
		end)
	end

	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = SCREEN_GUI_NAME
	screenGui.ResetOnSpawn = false
	screenGui.IgnoreGuiInset = true
	screenGui.ClipToDeviceSafeArea = false
	screenGui.DisplayOrder = CONFIG.DisplayOrder
	screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	screenGui:SetAttribute(SYSTEM_ATTRIBUTE_KEY, true)
	screenGui.Parent = playerGui

	State.ScreenGui = screenGui
	return screenGui
end

local function cloneVisualBasePart(sourcePart: BasePart, relativeCFrame: CFrame): BasePart?
	local prevArchivable = sourcePart.Archivable
	if not prevArchivable then
		pcall(function()
			sourcePart.Archivable = true
		end)
	end

	local cloneSuccess, clonedObj = pcall(function()
		return sourcePart:Clone()
	end)

	if not prevArchivable then
		pcall(function()
			sourcePart.Archivable = false
		end)
	end

	if not cloneSuccess or not clonedObj or not clonedObj:IsA("BasePart") then
		return nil
	end

	local clonedChildren = clonedObj:GetChildren()
	for index = 1, #clonedChildren do
		local child = clonedChildren[index]
		local keepChild = child:IsA("DataModelMesh")
			or child:IsA("Decal")
			or child:IsA("Texture")
			or child:IsA("SurfaceAppearance")
		if not keepChild then
			child:Destroy()
		end
	end

	clonedObj.Anchored = true
	clonedObj.CanCollide = false
	clonedObj.CanQuery = false
	clonedObj.CanTouch = false
	clonedObj.CastShadow = false
	clonedObj.AssemblyLinearVelocity = Vector3.zero
	clonedObj.AssemblyAngularVelocity = Vector3.zero
	clonedObj.CFrame = relativeCFrame

	return clonedObj
end

local function countCharacterVisualParts(characterModel: Instance): number
	local count = 0
	local descendants = characterModel:GetDescendants()
	for index = 1, #descendants do
		local item = descendants[index]
		if item:IsA("BasePart") and item.Transparency < 1 then
			count += 1
		end
	end
	return count
end

local function populateMorphPortrait(card: MorphCardVisual, characterModel: Instance)
	local worldModel = card.PortraitWorld
	local existingChildren = worldModel:GetChildren()
	for index = 1, #existingChildren do
		existingChildren[index]:Destroy()
	end

	local headPart = findCharacterHeadPart(characterModel)
	if not headPart then
		return
	end

	local headCF = headPart.CFrame
	local portraitModel = Instance.new("Model")
	portraitModel.Name = "MorphPortraitModel"
	portraitModel.Parent = worldModel

	local minX = -headPart.Size.X * 0.5
	local maxX = headPart.Size.X * 0.5
	local minY = -headPart.Size.Y * 0.5
	local maxY = headPart.Size.Y * 0.5
	local hasAnyPart = false

	local allParts: { BasePart } = {}
	if characterModel:IsA("BasePart") then
		table.insert(allParts, characterModel)
	end
	local descendants = characterModel:GetDescendants()
	for index = 1, #descendants do
		local item = descendants[index]
		if item:IsA("BasePart") and item.Transparency < 1 then
			table.insert(allParts, item)
		end
	end

	for index = 1, #allParts do
		local sourcePart = allParts[index]
		local relCF = headCF:ToObjectSpace(sourcePart.CFrame)
		if relCF.Position.Magnitude <= CONFIG.PortraitCaptureRadiusStuds then
			local clonedPart = cloneVisualBasePart(sourcePart, relCF)
			if clonedPart then
				clonedPart.Parent = portraitModel
				hasAnyPart = true

				if relCF.Position.Magnitude <= 3.0 then
					local halfSize = sourcePart.Size * 0.5
					local pMinX = relCF.Position.X - halfSize.X
					local pMaxX = relCF.Position.X + halfSize.X
					local pMinY = relCF.Position.Y - halfSize.Y
					local pMaxY = relCF.Position.Y + halfSize.Y
					if pMinX < minX then
						minX = pMinX
					end
					if pMaxX > maxX then
						maxX = pMaxX
					end
					if pMinY < minY then
						minY = pMinY
					end
					if pMaxY > maxY then
						maxY = pMaxY
					end
				end
			end
		end
	end

	if not hasAnyPart then
		return
	end

	local spanX = math.max(maxX - minX, 1.4)
	local spanY = math.max(maxY - minY, 1.4)
	local portraitSpan = math.clamp(math.max(spanX, spanY), 1.8, 4.6)
	local centerX = (minX + maxX) * 0.5
	local centerY = math.clamp((minY + maxY) * 0.5, -0.45, 0.85)
	local fovRad = math.rad(CONFIG.PortraitCameraFov)
	local camDist = (portraitSpan * 0.62) / math.tan(fovRad * 0.5)

	local lookTarget = Vector3.new(centerX, centerY, 0)
	local camPos = Vector3.new(centerX + portraitSpan * 0.08, centerY + portraitSpan * 0.04, -camDist)
	card.PortraitCamera.FieldOfView = CONFIG.PortraitCameraFov
	card.PortraitCamera.CFrame = CFrame.lookAt(camPos, lookTarget)
end

local function createMorphCard(parentGui: ScreenGui): MorphCardVisual
	local rootFrame = Instance.new("Frame")
	rootFrame.Name = "MorphInfoCard"
	rootFrame.AnchorPoint = Vector2.new(0.5, 1)
	rootFrame.Position = UDim2.fromOffset(0, 0)
	rootFrame.Size = UDim2.fromOffset(CONFIG.PanelWidthPx, CONFIG.PanelHeightPx)
	rootFrame.BackgroundColor3 = CONFIG.PanelBackgroundColor
	rootFrame.BackgroundTransparency = CONFIG.PanelBackgroundTransparency
	rootFrame.BorderSizePixel = 0
	rootFrame.ClipsDescendants = false
	rootFrame.Visible = false
	rootFrame.Active = false
	rootFrame:SetAttribute(SYSTEM_ATTRIBUTE_KEY, true)
	rootFrame.Parent = parentGui

	local panelCorner = Instance.new("UICorner")
	panelCorner.CornerRadius = UDim.new(0, CONFIG.PanelCornerRadiusPx)
	panelCorner.Parent = rootFrame

	local panelScale = Instance.new("UIScale")
	panelScale.Scale = 1
	panelScale.Parent = rootFrame

	local portraitFrame = Instance.new("ViewportFrame")
	portraitFrame.Name = "MorphPortrait"
	portraitFrame.AnchorPoint = Vector2.new(0, 0.5)
	portraitFrame.Position = UDim2.new(0, 8, 0.5, 0)
	portraitFrame.Size = UDim2.fromOffset(CONFIG.PortraitSizePx, CONFIG.PortraitSizePx)
	portraitFrame.BackgroundColor3 = CONFIG.PortraitBackgroundColor
	portraitFrame.BackgroundTransparency = CONFIG.PortraitBackgroundTransparency
	portraitFrame.BorderSizePixel = 0
	portraitFrame.Ambient = Color3.fromRGB(220, 220, 228)
	portraitFrame.LightColor = Color3.fromRGB(255, 255, 255)
	portraitFrame.LightDirection = Vector3.new(-0.35, -0.55, 0.75)
	portraitFrame.ImageTransparency = 0
	portraitFrame.Active = false
	portraitFrame.Parent = rootFrame

	local portraitCorner = Instance.new("UICorner")
	portraitCorner.CornerRadius = UDim.new(0, CONFIG.PortraitCornerRadiusPx)
	portraitCorner.Parent = portraitFrame

	local portraitWorld = Instance.new("WorldModel")
	portraitWorld.Name = "PortraitWorld"
	portraitWorld.Parent = portraitFrame

	local portraitCamera = Instance.new("Camera")
	portraitCamera.Name = "PortraitCamera"
	portraitCamera.FieldOfView = CONFIG.PortraitCameraFov
	portraitCamera.Parent = portraitFrame
	portraitFrame.CurrentCamera = portraitCamera

	local contentLeftPx = 8 + CONFIG.PortraitSizePx + 10
	local contentContainer = Instance.new("Frame")
	contentContainer.Name = "ContentContainer"
	contentContainer.AnchorPoint = Vector2.new(0, 0)
	contentContainer.Position = UDim2.new(0, contentLeftPx, 0, 7)
	contentContainer.Size = UDim2.new(1, -(contentLeftPx + 10), 1, -14)
	contentContainer.BackgroundTransparency = 1
	contentContainer.BorderSizePixel = 0
	contentContainer.Active = false
	contentContainer.Parent = rootFrame

	local topRow = Instance.new("Frame")
	topRow.Name = "TopRow"
	topRow.AnchorPoint = Vector2.new(0, 0)
	topRow.Position = UDim2.new(0, 0, 0, 0)
	topRow.Size = UDim2.new(1, 0, 0, 17)
	topRow.BackgroundTransparency = 1
	topRow.BorderSizePixel = 0
	topRow.Active = false
	topRow.Parent = contentContainer

	local morphNameLabel = Instance.new("TextLabel")
	morphNameLabel.Name = "MorphNameLabel"
	morphNameLabel.AnchorPoint = Vector2.new(0, 0.5)
	morphNameLabel.Position = UDim2.new(0, 0, 0.5, 0)
	morphNameLabel.Size = UDim2.new(0.62, 0, 1, 0)
	morphNameLabel.BackgroundTransparency = 1
	morphNameLabel.BorderSizePixel = 0
	morphNameLabel.Font = CONFIG.TextFont
	morphNameLabel.Text = "Morph"
	morphNameLabel.TextColor3 = CONFIG.MorphNameColor
	morphNameLabel.TextSize = CONFIG.MorphNameTextSize
	morphNameLabel.TextTransparency = 0
	morphNameLabel.TextStrokeTransparency = 1
	morphNameLabel.TextTruncate = Enum.TextTruncate.AtEnd
	morphNameLabel.TextXAlignment = Enum.TextXAlignment.Left
	morphNameLabel.TextYAlignment = Enum.TextYAlignment.Center
	morphNameLabel.Active = false
	morphNameLabel.Parent = topRow

	local healthLabel = Instance.new("TextLabel")
	healthLabel.Name = "HealthLabel"
	healthLabel.AnchorPoint = Vector2.new(1, 0.5)
	healthLabel.Position = UDim2.new(1, 0, 0.5, 0)
	healthLabel.Size = UDim2.new(0.38, 0, 1, 0)
	healthLabel.BackgroundTransparency = 1
	healthLabel.BorderSizePixel = 0
	healthLabel.Font = CONFIG.TextFont
	healthLabel.Text = "100/100"
	healthLabel.TextColor3 = CONFIG.HealthTextColor
	healthLabel.TextSize = CONFIG.HealthTextSize
	healthLabel.TextTransparency = 0
	healthLabel.TextStrokeTransparency = 1
	healthLabel.TextXAlignment = Enum.TextXAlignment.Right
	healthLabel.TextYAlignment = Enum.TextYAlignment.Center
	healthLabel.Active = false
	healthLabel.Parent = topRow

	local displayNameLabel = Instance.new("TextLabel")
	displayNameLabel.Name = "DisplayNameLabel"
	displayNameLabel.AnchorPoint = Vector2.new(0, 0)
	displayNameLabel.Position = UDim2.new(0, 0, 0, 18)
	displayNameLabel.Size = UDim2.new(1, 0, 0, 14)
	displayNameLabel.BackgroundTransparency = 1
	displayNameLabel.BorderSizePixel = 0
	displayNameLabel.Font = CONFIG.TextFont
	displayNameLabel.Text = "Player"
	displayNameLabel.TextColor3 = CONFIG.DisplayNameColor
	displayNameLabel.TextSize = CONFIG.DisplayNameTextSize
	displayNameLabel.TextTransparency = 0
	displayNameLabel.TextStrokeTransparency = 1
	displayNameLabel.TextTruncate = Enum.TextTruncate.AtEnd
	displayNameLabel.TextXAlignment = Enum.TextXAlignment.Left
	displayNameLabel.TextYAlignment = Enum.TextYAlignment.Center
	displayNameLabel.Active = false
	displayNameLabel.Parent = contentContainer

	local barTrack = Instance.new("Frame")
	barTrack.Name = "HealthBarTrack"
	barTrack.AnchorPoint = Vector2.new(0, 1)
	barTrack.Position = UDim2.new(0, 0, 1, 0)
	barTrack.Size = UDim2.new(1, 0, 0, CONFIG.TrackHeightPx)
	barTrack.BackgroundColor3 = CONFIG.TrackBackgroundColor
	barTrack.BackgroundTransparency = CONFIG.TrackBackgroundTransparency
	barTrack.BorderSizePixel = 0
	barTrack.ClipsDescendants = true
	barTrack.Active = false
	barTrack.Parent = contentContainer

	local trackCorner = Instance.new("UICorner")
	trackCorner.CornerRadius = UDim.new(0, CONFIG.TrackCornerRadiusPx)
	trackCorner.Parent = barTrack

	local barFill = Instance.new("Frame")
	barFill.Name = "HealthBarFill"
	barFill.AnchorPoint = Vector2.new(0, 0)
	barFill.Position = UDim2.fromScale(0, 0)
	barFill.Size = UDim2.fromScale(1, 1)
	barFill.BackgroundColor3 = Color3.new(1, 1, 1)
	barFill.BackgroundTransparency = 0
	barFill.BorderSizePixel = 0
	barFill.Visible = true
	barFill.Active = false
	barFill.Parent = barTrack

	local fillCorner = Instance.new("UICorner")
	fillCorner.CornerRadius = UDim.new(0, CONFIG.TrackCornerRadiusPx)
	fillCorner.Parent = barFill

	local barGradient = Instance.new("UIGradient")
	barGradient.Name = "LesbianSyncGradient"
	barGradient.Rotation = 0
	barGradient.Parent = barFill

	return {
		RootFrame = rootFrame,
		PanelScale = panelScale,
		PortraitFrame = portraitFrame,
		PortraitWorld = portraitWorld,
		PortraitCamera = portraitCamera,
		MorphNameLabel = morphNameLabel,
		DisplayNameLabel = displayNameLabel,
		HealthLabel = healthLabel,
		BarTrack = barTrack,
		BarFill = barFill,
		BarGradient = barGradient,
	}
end

local function destroyTrackedEntry(characterModel: Instance)
	local entry = State.TrackedEntries[characterModel]
	if not entry then
		return
	end

	if entry.Card and entry.Card.RootFrame then
		pcall(function()
			entry.Card.RootFrame:Destroy()
		end)
	end

	State.TrackedEntries[characterModel] = nil
end

local function scanAllMorphCharacters()
	local screenGui = ensureScreenGui()
	local activeMatches: { [Instance]: MorphMatchInfo } = {}

	local teachersFolder = workspace:FindFirstChild(TEACHERS_FOLDER_NAME)
	if teachersFolder then
		local teacherChildren = teachersFolder:GetChildren()
		for index = 1, #teacherChildren do
			local characterModel = teacherChildren[index]
			local matchInfo = detectMorphOnTeacherModel(characterModel)
			if matchInfo then
				activeMatches[characterModel] = matchInfo
			end
		end
	end

	local alicesFolder = workspace:FindFirstChild(ALICES_FOLDER_NAME)
	if alicesFolder then
		local aliceChildren = alicesFolder:GetChildren()
		for index = 1, #aliceChildren do
			local characterModel = aliceChildren[index]
			local matchInfo = detectMorphOnAliceModel(characterModel)
			if matchInfo then
				activeMatches[characterModel] = matchInfo
			end
		end
	end

	-- ตรวจผู้เล่นทุกคนใน Players ที่อยู่ในทีม Teachers เพิ่มเติม เผื่อตัวละครไม่ได้อยู่ในโฟลเดอร์ Teachers
	local allPlayers = Players:GetPlayers()
	for index = 1, #allPlayers do
		local plr = allPlayers[index]
		local charModel = plr.Character
		if charModel and charModel:IsDescendantOf(workspace) and activeMatches[charModel] == nil then
			if isPlayerInTeachersTeam(plr) then
				local matchInfo = detectMorphOnTeacherModel(charModel)
				if matchInfo then
					activeMatches[charModel] = matchInfo
				end
			end
		end
	end

	local now = os.clock()

	for characterModel, matchInfo in pairs(activeMatches) do
		local existing = State.TrackedEntries[characterModel]
		if existing then
			local roleChanged = existing.RoleId ~= matchInfo.RoleId
			existing.Player = matchInfo.Player
			existing.RoleId = matchInfo.RoleId
			existing.MorphName = matchInfo.MorphName
			existing.DisplayName = matchInfo.DisplayName
			existing.Card.MorphNameLabel.Text = matchInfo.MorphName
			existing.Card.DisplayNameLabel.Text = matchInfo.DisplayName

			if existing.AnimState == "PopOut" then
				existing.AnimState = "PopIn"
				existing.AnimProgress = math.clamp(existing.CurrentPopScale, 0, 1)
			end

			local currentPartCount = countCharacterVisualParts(characterModel)
			if
				roleChanged
				or currentPartCount ~= existing.PortraitPartCount
				or (now - existing.LastPortraitRefreshTime) >= CONFIG.PortraitRefreshSeconds
			then
				populateMorphPortrait(existing.Card, characterModel)
				existing.PortraitPartCount = currentPartCount
				existing.LastPortraitRefreshTime = now
			end
		else
			local card = createMorphCard(screenGui)
			card.MorphNameLabel.Text = matchInfo.MorphName
			card.DisplayNameLabel.Text = matchInfo.DisplayName
			populateMorphPortrait(card, characterModel)

			local health, maxHealth = readCharacterHealth(characterModel)
			local initialRatio = computeHealthRatio(health, maxHealth)
			local anchorPos = computeHeadAnchorWorldPosition(characterModel)

			State.TrackedEntries[characterModel] = {
				CharacterModel = characterModel,
				Player = matchInfo.Player,
				RoleId = matchInfo.RoleId,
				MorphName = matchInfo.MorphName,
				DisplayName = matchInfo.DisplayName,
				Card = card,
				AnimState = "PopIn",
				AnimProgress = 0,
				CurrentPopScale = 0,
				CurrentVisibleAlpha = 0,
				CurrentHealthRatio = initialRatio,
				LastHealth = health,
				LastMaxHealth = maxHealth,
				LastAnchorPos = anchorPos,
				SmoothedScreenPos = nil,
				LastPortraitRefreshTime = now,
				PortraitPartCount = countCharacterVisualParts(characterModel),
			}
		end
	end

	for characterModel, entry in pairs(State.TrackedEntries) do
		if activeMatches[characterModel] == nil then
			if entry.AnimState ~= "PopOut" then
				entry.AnimState = "PopOut"
				entry.AnimProgress = 0
			end
		end
	end
end

local function rebindFolderWatchers()
	if State.TeachersDescAddedConn then
		State.TeachersDescAddedConn:Disconnect()
		State.TeachersDescAddedConn = nil
	end
	if State.TeachersDescRemovingConn then
		State.TeachersDescRemovingConn:Disconnect()
		State.TeachersDescRemovingConn = nil
	end
	if State.AlicesDescAddedConn then
		State.AlicesDescAddedConn:Disconnect()
		State.AlicesDescAddedConn = nil
	end
	if State.AlicesDescRemovingConn then
		State.AlicesDescRemovingConn:Disconnect()
		State.AlicesDescRemovingConn = nil
	end
	if State.DebrisDescAddedConn then
		State.DebrisDescAddedConn:Disconnect()
		State.DebrisDescAddedConn = nil
	end
	if State.DebrisDescRemovingConn then
		State.DebrisDescRemovingConn:Disconnect()
		State.DebrisDescRemovingConn = nil
	end

	local teachersFolder = workspace:FindFirstChild(TEACHERS_FOLDER_NAME)
	if teachersFolder then
		State.TeachersDescAddedConn = teachersFolder.DescendantAdded:Connect(function()
			State.ScanAccumulator = CONFIG.ScanIntervalSeconds
		end)
		State.TeachersDescRemovingConn = teachersFolder.DescendantRemoving:Connect(function()
			State.ScanAccumulator = CONFIG.ScanIntervalSeconds
		end)
	end

	local alicesFolder = workspace:FindFirstChild(ALICES_FOLDER_NAME)
	if alicesFolder then
		State.AlicesDescAddedConn = alicesFolder.DescendantAdded:Connect(function()
			State.ScanAccumulator = CONFIG.ScanIntervalSeconds
		end)
		State.AlicesDescRemovingConn = alicesFolder.DescendantRemoving:Connect(function()
			State.ScanAccumulator = CONFIG.ScanIntervalSeconds
		end)
	end

	local debrisFolder = workspace:FindFirstChild(DEBRIS_FOLDER_NAME)
	if debrisFolder then
		State.DebrisDescAddedConn = debrisFolder.DescendantAdded:Connect(function()
			State.ScanAccumulator = CONFIG.ScanIntervalSeconds
		end)
		State.DebrisDescRemovingConn = debrisFolder.DescendantRemoving:Connect(function()
			State.ScanAccumulator = CONFIG.ScanIntervalSeconds
		end)
	end
end

local function updateEntryVisual(
	entry: TrackedMorphEntry,
	deltaTime: number,
	camera: Camera,
	swipePhase: number
): boolean
	local card = entry.Card
	if not card.RootFrame or card.RootFrame.Parent == nil then
		return false
	end

	if entry.CharacterModel:IsDescendantOf(workspace) then
		local health, maxHealth = readCharacterHealth(entry.CharacterModel)
		entry.LastHealth = health
		entry.LastMaxHealth = maxHealth

		local liveAnchor = computeHeadAnchorWorldPosition(entry.CharacterModel)
		if liveAnchor then
			entry.LastAnchorPos = liveAnchor
		end

		if entry.Player and entry.Player.Parent == Players then
			local liveDisplayName = if entry.Player.DisplayName ~= ""
				then entry.Player.DisplayName
				else entry.Player.Name
			if liveDisplayName ~= entry.DisplayName then
				entry.DisplayName = liveDisplayName
				card.DisplayNameLabel.Text = liveDisplayName
			end
		end
	elseif entry.AnimState ~= "PopOut" then
		entry.AnimState = "PopOut"
		entry.AnimProgress = 0
	end

	if entry.AnimState == "PopIn" then
		entry.AnimProgress = math.min(entry.AnimProgress + deltaTime / CONFIG.PopInDuration, 1)
		entry.CurrentPopScale = math.max(easeOutBack(entry.AnimProgress, CONFIG.PopInOvershoot), 0)
		entry.CurrentVisibleAlpha = smoothStep(math.clamp(entry.AnimProgress / 0.55, 0, 1))
		if entry.AnimProgress >= 1 then
			entry.AnimState = "Active"
			entry.AnimProgress = 1
			entry.CurrentPopScale = 1
			entry.CurrentVisibleAlpha = 1
		end
	elseif entry.AnimState == "Active" then
		local scaleAlpha = dampFactor(CONFIG.ScaleLerpSpeed, deltaTime)
		local visAlpha = dampFactor(CONFIG.AlphaLerpSpeed, deltaTime)
		entry.CurrentPopScale = entry.CurrentPopScale + (1 - entry.CurrentPopScale) * scaleAlpha
		entry.CurrentVisibleAlpha = entry.CurrentVisibleAlpha + (1 - entry.CurrentVisibleAlpha) * visAlpha
	elseif entry.AnimState == "PopOut" then
		entry.AnimProgress = math.min(entry.AnimProgress + deltaTime / CONFIG.PopOutDuration, 1)
		entry.CurrentPopScale = math.max(1 - easeInBack(entry.AnimProgress, CONFIG.PopOutOvershoot), 0)

		if entry.AnimProgress <= CONFIG.PopOutFadeStart then
			entry.CurrentVisibleAlpha = 1
		else
			local fadeT = (entry.AnimProgress - CONFIG.PopOutFadeStart)
				/ math.max(1 - CONFIG.PopOutFadeStart, 0.01)
			entry.CurrentVisibleAlpha = 1 - smoothStep(fadeT)
		end

		if
			entry.AnimProgress >= 1
			or entry.CurrentPopScale <= 0.002
			or entry.CurrentVisibleAlpha <= 0.002
		then
			return false
		end
	end

	local anchorPos = entry.LastAnchorPos
	if not anchorPos then
		card.RootFrame.Visible = false
		return true
	end

	local viewportSize = camera.ViewportSize
	if viewportSize.X <= 0 or viewportSize.Y <= 0 then
		card.RootFrame.Visible = false
		return true
	end

	local camCF = camera.CFrame
	local camPoint = camCF:PointToObjectSpace(anchorPos)
	if camPoint.Z >= -CONFIG.NearClipZ then
		card.RootFrame.Visible = false
		return true
	end

	local depth = -camPoint.Z
	local viewportWidth = viewportSize.X
	local viewportHeight = viewportSize.Y
	local halfWidth = viewportWidth * 0.5
	local halfHeight = viewportHeight * 0.5
	local tanHalfFov = math.tan(math.rad(camera.FieldOfView * 0.5))
	local focalLength = halfHeight / tanHalfFov

	local targetScreenX = halfWidth + (camPoint.X / depth) * focalLength
	local targetScreenY = halfHeight - (camPoint.Y / depth) * focalLength
	local targetScreenVec = Vector2.new(targetScreenX, targetScreenY)

	if entry.SmoothedScreenPos == nil then
		entry.SmoothedScreenPos = targetScreenVec
	else
		local posAlpha = dampFactor(CONFIG.PositionLerpSpeed, deltaTime)
		entry.SmoothedScreenPos = entry.SmoothedScreenPos:Lerp(targetScreenVec, posAlpha)
	end

	local drawPos = entry.SmoothedScreenPos :: Vector2
	local marginX = CONFIG.PanelWidthPx
	local marginY = CONFIG.PanelHeightPx
	if
		drawPos.X + marginX < 0
		or drawPos.X - marginX > viewportWidth
		or drawPos.Y + marginY < 0
		or drawPos.Y - marginY > viewportHeight
	then
		card.RootFrame.Visible = false
		return true
	end

	local distanceT = math.clamp(
		(depth - CONFIG.ScaleStartDistanceStuds)
			/ math.max(CONFIG.ScaleEndDistanceStuds - CONFIG.ScaleStartDistanceStuds, 1),
		0,
		1
	)
	local distanceScale = CONFIG.MaxDistanceScale
		+ (CONFIG.MinDistanceScale - CONFIG.MaxDistanceScale) * distanceT
	local finalScale = math.max(distanceScale * entry.CurrentPopScale, 0.001)

	local targetHealthRatio = computeHealthRatio(entry.LastHealth, entry.LastMaxHealth)
	local healthAlpha = dampFactor(CONFIG.HealthBarLerpSpeed, deltaTime)
	entry.CurrentHealthRatio = entry.CurrentHealthRatio + (targetHealthRatio - entry.CurrentHealthRatio) * healthAlpha

	local alpha = entry.CurrentVisibleAlpha
	card.RootFrame.Position = UDim2.fromOffset(drawPos.X, drawPos.Y)
	card.PanelScale.Scale = finalScale
	card.RootFrame.Visible = true

	card.RootFrame.BackgroundTransparency = fadeTransparency(CONFIG.PanelBackgroundTransparency, alpha)
	card.PortraitFrame.BackgroundTransparency = fadeTransparency(CONFIG.PortraitBackgroundTransparency, alpha)
	card.PortraitFrame.ImageTransparency = fadeTransparency(0, alpha)
	card.MorphNameLabel.TextTransparency = fadeTransparency(0, alpha)
	card.DisplayNameLabel.TextTransparency = fadeTransparency(0, alpha)
	card.HealthLabel.TextTransparency = fadeTransparency(0, alpha)
	card.HealthLabel.Text = formatHealthText(entry.LastHealth, entry.LastMaxHealth)
	card.BarTrack.BackgroundTransparency = fadeTransparency(CONFIG.TrackBackgroundTransparency, alpha)
	card.BarFill.BackgroundTransparency = fadeTransparency(0, alpha)
	card.BarFill.Visible = entry.CurrentHealthRatio > 0.002
	card.BarFill.Size = UDim2.fromScale(entry.CurrentHealthRatio, 1)
	card.BarGradient.Color = buildBarColorSequence(swipePhase, entry.CurrentHealthRatio)

	return true
end

local function onRenderStep(deltaTime: number)
	if not State.IsRunning then
		return
	end

	local swipePhase = syncPhaseFromOtherScripts()
	local screenGui = ensureScreenGui()
	screenGui:SetAttribute(SYNC_PHASE_ATTRIBUTE, swipePhase)

	State.ScanAccumulator += deltaTime
	if State.ScanAccumulator >= CONFIG.ScanIntervalSeconds then
		State.ScanAccumulator = 0
		scanAllMorphCharacters()
	end

	local camera = workspace.CurrentCamera
	if not camera then
		return
	end

	local toRemove: { Instance } = {}
	for characterModel, entry in pairs(State.TrackedEntries) do
		local keepEntry = updateEntryVisual(entry, deltaTime, camera, swipePhase)
		if not keepEntry then
			table.insert(toRemove, characterModel)
		end
	end

	for index = 1, #toRemove do
		destroyTrackedEntry(toRemove[index])
	end
end

local function cleanupAll()
	State.IsRunning = false

	pcall(function()
		RunService:UnbindFromRenderStep(RENDER_STEP_NAME)
	end)

	if State.WorkspaceChildAddedConn then
		State.WorkspaceChildAddedConn:Disconnect()
		State.WorkspaceChildAddedConn = nil
	end

	if State.WorkspaceChildRemovedConn then
		State.WorkspaceChildRemovedConn:Disconnect()
		State.WorkspaceChildRemovedConn = nil
	end

	if State.TeachersDescAddedConn then
		State.TeachersDescAddedConn:Disconnect()
		State.TeachersDescAddedConn = nil
	end

	if State.TeachersDescRemovingConn then
		State.TeachersDescRemovingConn:Disconnect()
		State.TeachersDescRemovingConn = nil
	end

	if State.AlicesDescAddedConn then
		State.AlicesDescAddedConn:Disconnect()
		State.AlicesDescAddedConn = nil
	end

	if State.AlicesDescRemovingConn then
		State.AlicesDescRemovingConn:Disconnect()
		State.AlicesDescRemovingConn = nil
	end

	if State.DebrisDescAddedConn then
		State.DebrisDescAddedConn:Disconnect()
		State.DebrisDescAddedConn = nil
	end

	if State.DebrisDescRemovingConn then
		State.DebrisDescRemovingConn:Disconnect()
		State.DebrisDescRemovingConn = nil
	end

	if State.DestroyingConn then
		State.DestroyingConn:Disconnect()
		State.DestroyingConn = nil
	end

	local keysToClear: { Instance } = {}
	for characterModel in pairs(State.TrackedEntries) do
		table.insert(keysToClear, characterModel)
	end
	for index = 1, #keysToClear do
		destroyTrackedEntry(keysToClear[index])
	end

	if State.ScreenGui then
		pcall(function()
			State.ScreenGui:Destroy()
		end)
		State.ScreenGui = nil
	end
end

local function startSystem()
	cleanupOwnDuplicates()

	if State.IsRunning then
		return
	end

	State.IsRunning = true

	local globalTable = _G :: { [string]: any }
	globalTable[GLOBAL_CLEANUP_KEY] = cleanupAll

	local sharedTable = shared :: { [string]: any }
	sharedTable[GLOBAL_CLEANUP_KEY] = cleanupAll

	ensureTeacherStatsSpecs()
	ensureScreenGui()
	rebindFolderWatchers()
	scanAllMorphCharacters()

	State.WorkspaceChildAddedConn = workspace.ChildAdded:Connect(function(child: Instance)
		if
			child.Name == TEACHERS_FOLDER_NAME
			or child.Name == ALICES_FOLDER_NAME
			or child.Name == DEBRIS_FOLDER_NAME
		then
			rebindFolderWatchers()
			State.ScanAccumulator = CONFIG.ScanIntervalSeconds
		end
	end)

	State.WorkspaceChildRemovedConn = workspace.ChildRemoved:Connect(function(child: Instance)
		if
			child.Name == TEACHERS_FOLDER_NAME
			or child.Name == ALICES_FOLDER_NAME
			or child.Name == DEBRIS_FOLDER_NAME
		then
			rebindFolderWatchers()
			State.ScanAccumulator = CONFIG.ScanIntervalSeconds
		end
	end)

	RunService:BindToRenderStep(
		RENDER_STEP_NAME,
		Enum.RenderPriority.Camera.Value + 4,
		onRenderStep
	)

	if currentScript then
		State.DestroyingConn = currentScript.Destroying:Connect(cleanupAll)
	end
end

startSystem()
