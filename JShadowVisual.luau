--!strict

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Teams = game:GetService("Teams")

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui") :: PlayerGui
local currentScript: Instance? = script

-- ป้องกันสคริปต์ถูกรีเซ็ตหากถูกวางไว้ใน ScreenGui
if currentScript then
	local ancestorGui = currentScript:FindFirstAncestorWhichIsA("ScreenGui")
	if ancestorGui and ancestorGui.ResetOnSpawn then
		pcall(function()
			ancestorGui.ResetOnSpawn = false
		end)
	end
end

local STORAGE_FOLDER_NAME = "PlayerAfterimageVisuals"
local RENDER_STEP_NAME = "PlayerAfterimageRender"
local GLOBAL_CLEANUP_KEY = "__PlayerAfterimageCleanup__"
local FALLBACK_CLOCK_KEY = "__RainbowSwipeFallbackEpoch__"
local SYSTEM_ATTRIBUTE_KEY = "PlayerAfterimageSystem"

local SYNC_OUTLINE_GUI_NAME = "LockerRainbowOutlineGui"
local PLAYER_OUTLINE_GUI_NAME = "PlayerHandViewportOutlineGui"
local TEACHER_OUTLINE_GUI_NAME = "TeacherAliceViewportOutlineGui"
local SYNC_PHASE_ATTRIBUTE = "SwipePhase"
local SYNC_BEACON_NAME = "_PhaseSyncBeacon"
local SYNC_BEACON_DIAG_NAME = "BeaconEdge_3"
local SYNC_BEACON_MIN_X = 2
local SYNC_BEACON_MIN_Y = 2
local SYNC_BEACON_SPAN = 20
local SYNC_BEACON_THICKNESS = 2

local IGNORED_PARTS: { [string]: boolean } = {
	HumanoidRootPart = true,
}

local ALLOWED_MESH_CLASSES: { [string]: boolean } = {
	SpecialMesh = true,
	BlockMesh = true,
	CylinderMesh = true,
}

local CONFIG = {
	-- ซิงค์ชื่อโฟลเดอร์และทีมกับระบบหลัก
	AlicesFolderName = "Alices",
	TeachersFolderName = "Teachers",
	StudentsFolderName = "Students",
	TeacherTeamName = "Teachers",

	-- เป้าหมายที่จะมีเงา Ghost ตอนเดิน (false = ไม่หยุดทำงานแม้ตอนตาย/รีสปาวน์)
	IncludeLocalPlayer = true,
	IncludeTeacherAndAliceTargets = true,
	IgnoreDeadCharacters = false,

	-- ชุดสีไล่ระดับซิงค์กับ OutlineTeacher และ LockerRainbowOutlineGui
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

	-- ซิงค์จังหวะ 20 FPS กับ OutlineTeacher
	TargetBodyFPS = 20,
	SyncPoseWith20FPS = true,

	-- เงื่อนไขการเกิดเงาตอนเดิน/วิ่ง
	MinMoveSpeed = 2.0,
	MinSpawnDistance = 0.65,
	SpawnIntervalSeconds = 0.055,
	GhostLifetimeSeconds = 0.48,
	MaxGhostDistanceStuds = 150,

	-- ตั้งค่าระยะกันบังหน้าตัวละครและกันบังมุมกล้อง
	BehindOffsetStuds = 1.25,
	MinPlayerClearanceStuds = 1.65,
	MinCameraDistanceStuds = 4.2,
	HardCameraHideDistanceStuds = 2.4,

	-- ความโปร่งใส จังหวะโผล่และจางหาย
	StartTransparency = 0.42,
	EndTransparency = 1.0,
	FadeInRatio = 0.16,
	FadeOutStartRatio = 0.28,
	UseNeonGlow = true,
	GlowColorMultiplier = 0.92,

	-- พารามิเตอร์การไล่สีซิงค์กับ OutlineTeacher / OutlineTeacher_2 เป๊ะ
	ScreenGradientCycles = 2.0,
	RainbowSwipeSpeed = 0.45,
	HorizontalRainbowCycles = 0.85,
	VerticalRainbowCycles = 0.65,
	MatchScreenGradientProjection = true,
	BodyGradientScale = 0.16,
	TrailPhaseStep = 0.025,

	-- ชิ้นส่วนที่รวมอยู่ในเงาและจำนวน Pool ต่อตัวละคร
	IncludeHead = true,
	IncludeAccessories = true,
	IncludeEquippedTools = true,
	PartTransparencyThreshold = 0.95,
	ToolTransparencyThreshold = 0.65,
	LocalMaxGhostPoolSize = 10,
	OtherMaxGhostPoolSize = 6,

	-- จูนประสิทธิภาพเพื่อไม่ให้แลค
	FadeUpdateFPS = 30,
	TargetAuditIntervalSeconds = 1.25,
}

local GRADIENT_ANGLE_RAD = math.atan2(CONFIG.VerticalRainbowCycles, CONFIG.HorizontalRainbowCycles)
local GRADIENT_COS = math.cos(GRADIENT_ANGLE_RAD)
local GRADIENT_SIN = math.sin(GRADIENT_ANGLE_RAD)
local ABS_GRADIENT_COS = math.abs(GRADIENT_COS)
local ABS_GRADIENT_SIN = math.abs(GRADIENT_SIN)

type SourcePartEntry = {
	Original: BasePart,
	IsTool: boolean,
	HasSampledPose: boolean,
	SampledLocalCF: CFrame,
	SampledWorldCF: CFrame,
	SampledSize: Vector3,
}

type GhostPartLink = {
	Source: SourcePartEntry,
	Clone: BasePart,
	LastSize: Vector3,
	LastColor: Color3,
	LastTransparency: number,
	IsHidden: boolean,
}

type GhostSlot = {
	Model: Model,
	Parts: { GhostPartLink },
	Active: boolean,
	Elapsed: number,
	Duration: number,
	AnchorPos: Vector3,
	LastTransparency: number,
}

type TargetEntry = {
	Model: Model,
	IsLocal: boolean,
	RootPart: BasePart?,
	Humanoid: Humanoid?,
	SourceParts: { SourcePartEntry },
	KnownSources: { [BasePart]: boolean },
	Pool: { GhostSlot },
	PendingSourceRefresh: boolean,
	PendingFullReset: boolean,
	ActiveCount: number,
	SpawnAccumulator: number,
	StepIndex: number,
	LastSpawnPosition: Vector3,
	HasLastSpawnPosition: boolean,
	DescAddedConn: RBXScriptConnection?,
	DescRemovingConn: RBXScriptConnection?,
	AncestryConn: RBXScriptConnection?,
}

local State = {
	StorageFolder = nil :: Folder?,
	CachedSyncGui = nil :: ScreenGui?,
	TargetsByModel = {} :: { [Model]: TargetEntry },
	TargetList = {} :: { TargetEntry },
	DrainingSlots = {} :: { GhostSlot },

	FolderConns = {} :: { RBXScriptConnection },
	PlayerConns = {} :: { [Player]: { RBXScriptConnection } },
	GlobalConns = {} :: { RBXScriptConnection },
	DestroyingConn = nil :: RBXScriptConnection?,

	PendingFolderRebind = false,
	PendingTargetScan = true,

	SwipePhase = 0,
	FallbackEpoch = os.clock(),
	PoseAccumulator = 0,
	FadeAccumulator = 0,
	TargetAuditAccumulator = 0,
	TotalActiveGhosts = 0,
	IsRunning = false,
}

local function cleanupExistingDuplicates()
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

	local oldFolder = workspace:FindFirstChild(STORAGE_FOLDER_NAME)
	if oldFolder then
		pcall(function()
			oldFolder:Destroy()
		end)
	end

	if currentScript then
		pcall(function()
			currentScript:SetAttribute(SYSTEM_ATTRIBUTE_KEY, true)
		end)
		local scriptParent = currentScript.Parent
		if scriptParent then
			for _, sibling in ipairs(scriptParent:GetChildren()) do
				if sibling ~= currentScript and sibling:IsA("LuaSourceContainer") then
					if sibling:GetAttribute(SYSTEM_ATTRIBUTE_KEY) == true then
						pcall(function()
							sibling:Destroy()
						end)
					end
				end
			end
		end
	end
end

local function ensureStorageFolder(): Folder
	local current = State.StorageFolder
	if current and current.Parent == workspace then
		return current
	end

	local existing = workspace:FindFirstChild(STORAGE_FOLDER_NAME)
	if existing and existing:IsA("Folder") then
		State.StorageFolder = existing
		return existing
	elseif existing then
		pcall(function()
			existing:Destroy()
		end)
	end

	local folder = Instance.new("Folder")
	folder.Name = STORAGE_FOLDER_NAME
	folder:SetAttribute(SYSTEM_ATTRIBUTE_KEY, true)
	folder.Parent = workspace
	State.StorageFolder = folder
	return folder
end

local function findSyncOutlineGui(): ScreenGui?
	local cached = State.CachedSyncGui
	if cached and cached.Parent ~= nil then
		return cached
	end

	for _, guiName in ipairs({ SYNC_OUTLINE_GUI_NAME, PLAYER_OUTLINE_GUI_NAME, TEACHER_OUTLINE_GUI_NAME }) do
		local foundGui = playerGui:FindFirstChild(guiName)
		if foundGui and foundGui:IsA("ScreenGui") then
			State.CachedSyncGui = foundGui
			return foundGui
		end
	end

	local ok, coreGui = pcall(function()
		return game:GetService("CoreGui")
	end)
	if ok and coreGui then
		for _, guiName in ipairs({ SYNC_OUTLINE_GUI_NAME, PLAYER_OUTLINE_GUI_NAME, TEACHER_OUTLINE_GUI_NAME }) do
			local foundOk, coreFound = pcall(function()
				return coreGui:FindFirstChild(guiName)
			end)
			if foundOk and coreFound and coreFound:IsA("ScreenGui") then
				State.CachedSyncGui = coreFound
				return coreFound
			end
		end
	end

	State.CachedSyncGui = nil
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
	local startX = midX - math.cos(diagRad) * diagHalfTotal
	local startY = midY - math.sin(diagRad) * diagHalfTotal
	local normStartX = (startX - SYNC_BEACON_MIN_X) / SYNC_BEACON_SPAN
	local normStartY = (startY - SYNC_BEACON_MIN_Y) / SYNC_BEACON_SPAN

	local recovered = (
		normStartX * CONFIG.HorizontalRainbowCycles
		+ normStartY * CONFIG.VerticalRainbowCycles
		- hueStart
	) % 1
	if recovered < 0 then
		recovered += 1
	elseif recovered >= 1 then
		recovered -= 1
	end
	return recovered
end

local function syncPhaseFromOtherScripts(): number
	local outlineGui = findSyncOutlineGui()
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

		local decoded = decodePhaseFromBeacon(outlineGui)
		if decoded ~= nil then
			State.SwipePhase = decoded
			return decoded
		end
	end

	local elapsed = os.clock() - State.FallbackEpoch
	local fallbackPhase = (elapsed * CONFIG.RainbowSwipeSpeed) % 1
	if fallbackPhase < 0 then
		fallbackPhase += 1
	end
	State.SwipePhase = fallbackPhase
	return fallbackPhase
end

local function sampleGradientColor(t: number): Color3
	local wrapped = t % 1
	if wrapped < 0 then
		wrapped += 1
	elseif wrapped >= 1 then
		wrapped -= 1
	end

	local result: Color3
	if CONFIG.GradientMode == "Custom" then
		local colors = CONFIG.CustomGradientColors
		local colorCount = #colors
		if colorCount == 0 then
			result = Color3.new(1, 1, 1)
		elseif colorCount == 1 then
			result = colors[1]
		else
			local scaled = wrapped * colorCount
			local floorIndex = math.floor(scaled)
			local indexA = floorIndex + 1
			local indexB = (indexA % colorCount) + 1
			local alpha = scaled - floorIndex
			result = colors[indexA]:Lerp(colors[indexB], alpha)
		end
	else
		result = Color3.fromHSV(wrapped, 1, 1)
	end

	local mult = CONFIG.GlowColorMultiplier
	if mult ~= 1 then
		result = Color3.new(
			math.clamp(result.R * mult, 0, 1),
			math.clamp(result.G * mult, 0, 1),
			math.clamp(result.B * mult, 0, 1)
		)
	end
	return result
end

local function safeClone(instance: Instance): Instance?
	local wasArchivable = instance.Archivable
	if not wasArchivable then
		pcall(function()
			instance.Archivable = true
		end)
	end

	local ok, cloned = pcall(function()
		return instance:Clone()
	end)

	if not wasArchivable then
		pcall(function()
			instance.Archivable = false
		end)
	end

	if ok then
		return cloned
	end
	return nil
end

local function isInsideTool(instance: Instance, rootModel: Model): boolean
	local current: Instance? = instance
	while current and current ~= rootModel do
		if current:IsA("Tool") then
			return true
		end
		current = current.Parent
	end
	return false
end

local function findActiveCharacterRoot(model: Model, humanoid: Humanoid?): BasePart?
	local isDead = humanoid ~= nil and humanoid.Health <= 0
	local hrp = model:FindFirstChild("HumanoidRootPart")
	if hrp and hrp:IsA("BasePart") then
		if not isDead or hrp.AssemblyLinearVelocity.Magnitude >= CONFIG.MinMoveSpeed then
			return hrp
		end
	end

	for _, name in ipairs({ "UpperTorso", "Torso", "Head" }) do
		local part = model:FindFirstChild(name)
		if part and part:IsA("BasePart") then
			return part
		end
	end

	if hrp and hrp:IsA("BasePart") then
		return hrp
	end
	if model.PrimaryPart then
		return model.PrimaryPart
	end
	return model:FindFirstChildWhichIsA("BasePart", true)
end

local function createGhostPartClone(original: BasePart, parentModel: Model): BasePart?
	local cloned = safeClone(original)
	if not cloned or not cloned:IsA("BasePart") then
		if cloned then
			cloned:Destroy()
		end
		return nil
	end

	for _, desc in ipairs(cloned:GetDescendants()) do
		if desc.Parent ~= nil then
			if ALLOWED_MESH_CLASSES[desc.ClassName] then
				if desc:IsA("SpecialMesh") then
					desc.TextureId = ""
					desc.VertexColor = Vector3.new(1, 1, 1)
				end
			else
				desc:Destroy()
			end
		end
	end

	cloned.Name = original.Name .. "_Ghost"
	cloned.Anchored = true
	cloned.CanCollide = false
	cloned.CanTouch = false
	cloned.CanQuery = false
	cloned.CastShadow = false
	cloned.Massless = true
	cloned.Reflectance = 0
	cloned.Transparency = 1
	cloned.Material = if CONFIG.UseNeonGlow then Enum.Material.Neon else Enum.Material.SmoothPlastic

	pcall(function()
		(cloned :: any).AudioCanCollide = false
	end)

	if cloned:IsA("MeshPart") then
		pcall(function()
			cloned.TextureID = ""
		end)
	end

	cloned.Parent = parentModel
	return cloned
end

local function parkGhostSlot(slot: GhostSlot)
	slot.Active = false
	slot.LastTransparency = 1
	if slot.Model.Parent ~= nil then
		pcall(function()
			slot.Model.Parent = nil
		end)
	end
end

local function destroyOrDrainTargetPool(entry: TargetEntry)
	local pool = entry.Pool
	for i = 1, #pool do
		local slot = pool[i]
		if slot.Active and slot.Model and slot.Model.Parent ~= nil then
			-- ปล่อยให้เงาที่ค้างอยู่จางหายจนจบตอนตาย/รีสปาวน์ ไม่วาร์ปหายทันที
			table.insert(State.DrainingSlots, slot)
		else
			if slot.Active then
				State.TotalActiveGhosts = math.max(State.TotalActiveGhosts - 1, 0)
			end
			if slot.Model then
				pcall(function()
					slot.Model:Destroy()
				end)
			end
		end
	end
	table.clear(pool)
	table.clear(entry.SourceParts)
	table.clear(entry.KnownSources)
	entry.ActiveCount = 0
end

local function refreshTargetSources(entry: TargetEntry)
	local model = entry.Model
	if model.Parent == nil or not model:IsDescendantOf(workspace) then
		return
	end

	if not entry.Humanoid or entry.Humanoid.Parent == nil then
		entry.Humanoid = model:FindFirstChildOfClass("Humanoid")
	end

	local rootPart = findActiveCharacterRoot(model, entry.Humanoid)
	entry.RootPart = rootPart
	local rootCF = if rootPart then rootPart.CFrame else model:GetPivot()

	local addedAny = false
	for _, desc in ipairs(model:GetDescendants()) do
		if desc:IsA("BasePart") and not IGNORED_PARTS[desc.Name] and not entry.KnownSources[desc] then
			if not CONFIG.IncludeHead and desc.Name == "Head" then
				continue
			end

			local inTool = isInsideTool(desc, model)
			local isBodyPart = (desc.Parent == model)
			local allowed = false

			if inTool then
				allowed = CONFIG.IncludeEquippedTools
			elseif isBodyPart then
				allowed = true
			else
				allowed = CONFIG.IncludeAccessories
			end

			if allowed then
				entry.KnownSources[desc] = true
				local origCF = desc.CFrame
				local srcEntry: SourcePartEntry = {
					Original = desc,
					IsTool = inTool,
					HasSampledPose = true,
					SampledLocalCF = rootCF:ToObjectSpace(origCF),
					SampledWorldCF = origCF,
					SampledSize = desc.Size,
				}
				table.insert(entry.SourceParts, srcEntry)
				addedAny = true

				-- อัปเดต Slot ที่สร้างไว้แล้วให้มีชิ้นส่วนใหม่ทันที (เช่น ตอนรีสปาวน์หรือหยิบของ)
				local pool = entry.Pool
				for s = 1, #pool do
					local slot = pool[s]
					local clonePart = createGhostPartClone(desc, slot.Model)
					if clonePart then
						table.insert(slot.Parts, {
							Source = srcEntry,
							Clone = clonePart,
							LastSize = desc.Size,
							LastColor = clonePart.Color,
							LastTransparency = 1,
							IsHidden = true,
						})
					end
				end
			end
		end
	end

	if addedAny then
		entry.PendingSourceRefresh = false
	end
end

local function buildSingleGhostSlot(entry: TargetEntry): GhostSlot?
	if #entry.SourceParts == 0 then
		refreshTargetSources(entry)
	end

	local sources = entry.SourceParts
	if #sources == 0 then
		return nil
	end

	local slotIdx = #entry.Pool + 1
	local ghostModel = Instance.new("Model")
	ghostModel.Name = entry.Model.Name .. "_Afterimage_" .. tostring(slotIdx)

	local links: { GhostPartLink } = table.create(#sources)
	for i = 1, #sources do
		local src = sources[i]
		local origPart = src.Original
		if origPart.Parent ~= nil then
			local clonePart = createGhostPartClone(origPart, ghostModel)
			if clonePart then
				table.insert(links, {
					Source = src,
					Clone = clonePart,
					LastSize = origPart.Size,
					LastColor = clonePart.Color,
					LastTransparency = 1,
					IsHidden = true,
				})
			end
		end
	end

	ghostModel.Parent = nil

	local slot: GhostSlot = {
		Model = ghostModel,
		Parts = links,
		Active = false,
		Elapsed = 0,
		Duration = CONFIG.GhostLifetimeSeconds,
		AnchorPos = Vector3.zero,
		LastTransparency = 1,
	}
	table.insert(entry.Pool, slot)
	return slot
end

local function acquireGhostSlot(entry: TargetEntry): GhostSlot?
	if #entry.SourceParts == 0 then
		refreshTargetSources(entry)
	end
	if #entry.SourceParts == 0 then
		return nil
	end

	local pool = entry.Pool
	for i = 1, #pool do
		local slot = pool[i]
		if not slot.Active then
			return slot
		end
	end

	local poolCapacity = if entry.IsLocal then CONFIG.LocalMaxGhostPoolSize else CONFIG.OtherMaxGhostPoolSize
	if #pool < poolCapacity then
		return buildSingleGhostSlot(entry)
	end

	if #pool == 0 then
		return nil
	end

	local oldest = pool[1]
	for i = 2, #pool do
		if pool[i].Elapsed > oldest.Elapsed then
			oldest = pool[i]
		end
	end
	oldest.Active = false
	entry.ActiveCount = math.max(entry.ActiveCount - 1, 0)
	State.TotalActiveGhosts = math.max(State.TotalActiveGhosts - 1, 0)
	return oldest
end

local function sampleTargetPoseFor20FPS(entry: TargetEntry, rootCF: CFrame)
	local sources = entry.SourceParts
	for i = 1, #sources do
		local src = sources[i]
		local orig = src.Original
		if orig.Parent ~= nil then
			local origCF = orig.CFrame
			src.SampledWorldCF = origCF
			src.SampledLocalCF = rootCF:ToObjectSpace(origCF)
			src.SampledSize = orig.Size
			src.HasSampledPose = true
		end
	end
end

local function computeBackwardShift(rootCF: CFrame, velocity: Vector3): Vector3
	local offsetDist = CONFIG.BehindOffsetStuds
	if offsetDist <= 0 then
		return Vector3.zero
	end

	local flatVel = Vector3.new(velocity.X, 0, velocity.Z)
	local moveDir: Vector3
	if flatVel.Magnitude > 0.5 then
		moveDir = flatVel.Unit
	else
		local flatLook = Vector3.new(rootCF.LookVector.X, 0, rootCF.LookVector.Z)
		moveDir = if flatLook.Magnitude > 1e-4 then flatLook.Unit else rootCF.LookVector
	end

	return -moveDir * offsetDist
end

local function spawnAfterimageGhost(
	entry: TargetEntry,
	rootCF: CFrame,
	velocity: Vector3,
	currentPhase: number,
	camera: Camera?,
	camCF: CFrame,
	camPos: Vector3,
	viewportSize: Vector2,
	tanHalfFov: number,
	aspect: number
)
	local behindShift = computeBackwardShift(rootCF, velocity)
	local anchorPos = rootCF.Position + behindShift

	if camera ~= nil and (anchorPos - camPos).Magnitude <= CONFIG.HardCameraHideDistanceStuds then
		return
	end

	local slot = acquireGhostSlot(entry)
	if not slot then
		return
	end

	local storageFolder = ensureStorageFolder()

	-- ตรวจว่าโมเดลยังไม่ถูกทำลายจากคำสั่งล้าง workspace ของแมพ
	local parentOk = pcall(function()
		if slot.Model.Parent ~= storageFolder then
			slot.Model.Parent = storageFolder
		end
	end)
	if not parentOk then
		for idx, pooled in ipairs(entry.Pool) do
			if pooled == slot then
				table.remove(entry.Pool, idx)
				break
			end
		end
		slot = buildSingleGhostSlot(entry)
		if not slot then
			return
		end
		local retryOk = pcall(function()
			slot.Model.Parent = storageFolder
		end)
		if not retryOk then
			return
		end
	end

	entry.StepIndex += 1
	local stepPhase = (currentPhase - entry.StepIndex * CONFIG.TrailPhaseStep) % 1
	local useSteppedPose = CONFIG.TargetBodyFPS > 0 and CONFIG.SyncPoseWith20FPS
	local initialTrans = 1

	local vpW = viewportSize.X
	local vpH = viewportSize.Y
	local useScreenProj = CONFIG.MatchScreenGradientProjection and camera ~= nil and vpW > 0 and vpH > 0
	local screenNormDenom = math.max(vpW * ABS_GRADIENT_COS + vpH * ABS_GRADIENT_SIN, 1e-4)

	local cycles = CONFIG.ScreenGradientCycles
	local horizCycles = CONFIG.HorizontalRainbowCycles
	local vertCycles = CONFIG.VerticalRainbowCycles
	local bodyScale = CONFIG.BodyGradientScale

	local links = slot.Parts
	for i = 1, #links do
		local link = links[i]
		local src = link.Source
		local orig = src.Original
		local clone = link.Clone

		if orig.Parent ~= nil then
			local baseT = orig.Transparency
			local maxT = if src.IsTool then CONFIG.ToolTransparencyThreshold else CONFIG.PartTransparencyThreshold

			if baseT < maxT then
				local baseCF: CFrame
				local renderSize: Vector3
				if useSteppedPose and src.HasSampledPose then
					baseCF = if entry.IsLocal then (rootCF * src.SampledLocalCF) else src.SampledWorldCF
					renderSize = src.SampledSize
				else
					baseCF = orig.CFrame
					renderSize = orig.Size
				end

				local renderCF = baseCF + behindShift
				local worldPos = renderCF.Position

				local u: number
				if useScreenProj then
					local camSpace = camCF:PointToObjectSpace(worldPos)
					local z = math.max(-camSpace.Z, 0.15)
					local halfH = z * tanHalfFov
					local halfW = halfH * aspect
					local dx = (camSpace.X / (2 * halfW)) * vpW
					local dy = -(camSpace.Y / (2 * halfH)) * vpH
					u = 0.5 + (dx * GRADIENT_COS + dy * GRADIENT_SIN) / screenNormDenom
				else
					local localOffset = rootCF:PointToObjectSpace(worldPos)
					u = (localOffset.X * horizCycles - localOffset.Y * vertCycles) * bodyScale
				end

				local syncedHue = (u * cycles - stepPhase) % 1
				if syncedHue < 0 then
					syncedHue += 1
				end

				local newColor = sampleGradientColor(syncedHue)

				if renderSize ~= link.LastSize then
					link.LastSize = renderSize
					clone.Size = renderSize
				end
				clone.CFrame = renderCF
				if newColor ~= link.LastColor then
					link.LastColor = newColor
					clone.Color = newColor
				end
				if link.LastTransparency ~= initialTrans then
					link.LastTransparency = initialTrans
					clone.Transparency = initialTrans
				end
				link.IsHidden = false
			else
				if not link.IsHidden or link.LastTransparency ~= 1 then
					link.IsHidden = true
					link.LastTransparency = 1
					clone.Transparency = 1
				end
			end
		else
			entry.PendingFullReset = true
			if not link.IsHidden or link.LastTransparency ~= 1 then
				link.IsHidden = true
				link.LastTransparency = 1
				clone.Transparency = 1
			end
		end
	end

	slot.AnchorPos = anchorPos
	slot.Duration = CONFIG.GhostLifetimeSeconds
	slot.Elapsed = 0
	slot.LastTransparency = initialTrans
	slot.Active = true

	entry.ActiveCount += 1
	State.TotalActiveGhosts += 1
end

local function createTargetEntry(model: Model, isLocal: boolean): TargetEntry
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	local entry: TargetEntry = {
		Model = model,
		IsLocal = isLocal,
		RootPart = findActiveCharacterRoot(model, humanoid),
		Humanoid = humanoid,
		SourceParts = {},
		KnownSources = {},
		Pool = {},
		PendingSourceRefresh = true,
		PendingFullReset = false,
		ActiveCount = 0,
		SpawnAccumulator = 0,
		StepIndex = 0,
		LastSpawnPosition = Vector3.zero,
		HasLastSpawnPosition = false,
		DescAddedConn = nil,
		DescRemovingConn = nil,
		AncestryConn = nil,
	}

	refreshTargetSources(entry)

	entry.DescAddedConn = model.DescendantAdded:Connect(function(desc: Instance)
		if desc:IsA("BasePart") then
			entry.PendingSourceRefresh = true
		elseif desc:IsA("Humanoid") then
			entry.Humanoid = desc
		end
	end)

	entry.DescRemovingConn = model.DescendantRemoving:Connect(function(desc: Instance)
		if desc:IsA("BasePart") and entry.KnownSources[desc] then
			entry.PendingFullReset = true
		end
	end)

	entry.AncestryConn = model.AncestryChanged:Connect(function()
		State.PendingTargetScan = true
	end)

	return entry
end

local function destroyTargetEntry(entry: TargetEntry)
	if entry.DescAddedConn then
		entry.DescAddedConn:Disconnect()
		entry.DescAddedConn = nil
	end
	if entry.DescRemovingConn then
		entry.DescRemovingConn:Disconnect()
		entry.DescRemovingConn = nil
	end
	if entry.AncestryConn then
		entry.AncestryConn:Disconnect()
		entry.AncestryConn = nil
	end

	destroyOrDrainTargetPool(entry)
end

local function getOwningPlayer(model: Model): Player?
	local plr = Players:GetPlayerFromCharacter(model)
	if plr then
		return plr
	end

	local byName = Players:FindFirstChild(model.Name)
	if byName and byName:IsA("Player") then
		if byName.Character == model or byName.Character == nil then
			return byName
		end
	end

	return nil
end

local function getTeachersTeam(): Team?
	local found = Teams:FindFirstChild(CONFIG.TeacherTeamName)
	if found and found:IsA("Team") then
		return found
	end
	return nil
end

local function modelHasBasePart(model: Model): boolean
	if model.PrimaryPart ~= nil then
		return true
	end
	if model:FindFirstChildOfClass("BasePart") ~= nil then
		return true
	end
	return model:FindFirstChildWhichIsA("BasePart", true) ~= nil
end

local function collectModelsFromContainer(container: Instance, outList: { Model })
	for _, child in ipairs(container:GetChildren()) do
		if child:IsA("Model") then
			table.insert(outList, child)
		elseif child:IsA("Folder") then
			for _, subChild in ipairs(child:GetChildren()) do
				if subChild:IsA("Model") then
					table.insert(outList, subChild)
				end
			end
		end
	end
end

local function syncTargets()
	local desired: { [Model]: boolean } = {}
	local localChar = localPlayer.Character

	-- เพิ่มตัวละครของเราทันทีที่เกิด (แม้ชิ้นส่วนยังไม่โหลดครบในเฟรมแรก)
	if CONFIG.IncludeLocalPlayer and localChar and localChar:IsDescendantOf(workspace) then
		desired[localChar] = true
	end

	if CONFIG.IncludeTeacherAndAliceTargets then
		local candidateModels: { Model } = {}

		local alicesFolder = workspace:FindFirstChild(CONFIG.AlicesFolderName)
		if alicesFolder then
			table.clear(candidateModels)
			collectModelsFromContainer(alicesFolder, candidateModels)
			for i = 1, #candidateModels do
				local model = candidateModels[i]
				if modelHasBasePart(model) then
					desired[model] = true
				end
			end
		end

		local teachersTeam = getTeachersTeam()
		if teachersTeam then
			for _, folderName in ipairs({ CONFIG.TeachersFolderName, CONFIG.StudentsFolderName }) do
				local folder = workspace:FindFirstChild(folderName)
				if folder then
					table.clear(candidateModels)
					collectModelsFromContainer(folder, candidateModels)
					for i = 1, #candidateModels do
						local model = candidateModels[i]
						local owner = getOwningPlayer(model)
						if owner and owner.Team == teachersTeam then
							if modelHasBasePart(model) then
								desired[model] = true
							end
						end
					end
				end
			end
		end
	end

	local changed = false
	local toRemove: { Model } = {}
	for model, entry in pairs(State.TargetsByModel) do
		if not desired[model] or not model:IsDescendantOf(workspace) then
			table.insert(toRemove, model)
			destroyTargetEntry(entry)
			changed = true
		end
	end
	for i = 1, #toRemove do
		State.TargetsByModel[toRemove[i]] = nil
	end

	for model in pairs(desired) do
		local isLocal = (localChar ~= nil and model == localChar)
		local existing = State.TargetsByModel[model]
		if existing == nil then
			State.TargetsByModel[model] = createTargetEntry(model, isLocal)
			changed = true
		else
			existing.IsLocal = isLocal
		end
	end

	if changed or #State.TargetList == 0 then
		table.clear(State.TargetList)
		for _, entry in pairs(State.TargetsByModel) do
			table.insert(State.TargetList, entry)
		end
	end
end

local function disconnectFolderConnections()
	for i = 1, #State.FolderConns do
		State.FolderConns[i]:Disconnect()
	end
	table.clear(State.FolderConns)
end

local function bindTrackedFolders()
	disconnectFolderConnections()

	for _, folderName in ipairs({
		CONFIG.AlicesFolderName,
		CONFIG.TeachersFolderName,
		CONFIG.StudentsFolderName,
	}) do
		local folder = workspace:FindFirstChild(folderName)
		if folder then
			table.insert(
				State.FolderConns,
				folder.ChildAdded:Connect(function()
					State.PendingTargetScan = true
				end)
			)
			table.insert(
				State.FolderConns,
				folder.ChildRemoved:Connect(function()
					State.PendingTargetScan = true
				end)
			)
		end
	end
end

local function watchPlayer(player: Player)
	if State.PlayerConns[player] then
		return
	end

	local conns: { RBXScriptConnection } = {}
	table.insert(
		conns,
		player:GetPropertyChangedSignal("Team"):Connect(function()
			State.PendingTargetScan = true
		end)
	)
	table.insert(
		conns,
		player.CharacterAdded:Connect(function()
			State.PendingTargetScan = true
		end)
	)
	table.insert(
		conns,
		player.CharacterRemoving:Connect(function()
			State.PendingTargetScan = true
		end)
	)
	State.PlayerConns[player] = conns
end

local function unwatchPlayer(player: Player)
	local conns = State.PlayerConns[player]
	if conns then
		for i = 1, #conns do
			conns[i]:Disconnect()
		end
		State.PlayerConns[player] = nil
	end
end

local function onRenderStep(deltaTime: number)
	if not State.IsRunning then
		return
	end

	local dt = if deltaTime > 0.1 then 0.1 else deltaTime
	State.TargetAuditAccumulator += dt

	if State.PendingFolderRebind then
		State.PendingFolderRebind = false
		bindTrackedFolders()
		State.PendingTargetScan = true
	end

	-- ตรวจจับกรณีเกิดใหม่หรือเปลี่ยนร่างทันทีโดยไม่ต้องรอครบ AuditInterval
	local currentLocalChar = localPlayer.Character
	if
		CONFIG.IncludeLocalPlayer
		and currentLocalChar
		and currentLocalChar:IsDescendantOf(workspace)
		and State.TargetsByModel[currentLocalChar] == nil
	then
		State.PendingTargetScan = true
	end

	if State.TargetAuditAccumulator >= CONFIG.TargetAuditIntervalSeconds then
		State.TargetAuditAccumulator = 0
		State.PendingTargetScan = true
	end

	if State.PendingTargetScan then
		State.PendingTargetScan = false
		syncTargets()
	end

	local targetList = State.TargetList
	local targetCount = #targetList
	if targetCount == 0 and State.TotalActiveGhosts <= 0 and #State.DrainingSlots == 0 then
		return
	end

	local shouldSamplePose = true
	if CONFIG.TargetBodyFPS > 0 and CONFIG.SyncPoseWith20FPS then
		local stepInterval = 1 / CONFIG.TargetBodyFPS
		State.PoseAccumulator += dt
		if State.PoseAccumulator >= stepInterval then
			State.PoseAccumulator %= stepInterval
			shouldSamplePose = true
		else
			shouldSamplePose = false
		end
	end

	local camera = workspace.CurrentCamera
	local camCF = if camera then camera.CFrame else CFrame.identity
	local camPos = camCF.Position
	local viewportSize = if camera then camera.ViewportSize else Vector2.zero
	local hasCam = camera ~= nil and viewportSize.X > 0 and viewportSize.Y > 0
	local tanHalfFov = if hasCam then math.tan(math.rad((camera :: Camera).FieldOfView * 0.5)) else 0.7
	local aspect = if hasCam then (viewportSize.X / viewportSize.Y) else 1.777
	local maxDist = CONFIG.MaxGhostDistanceStuds

	local currentPhase: number? = nil

	for i = 1, targetCount do
		local entry = targetList[i]
		local model = entry.Model

		if model.Parent == nil or not model:IsDescendantOf(workspace) then
			State.PendingTargetScan = true
		else
			if entry.PendingFullReset and entry.ActiveCount == 0 then
				entry.PendingFullReset = false
				destroyOrDrainTargetPool(entry)
				refreshTargetSources(entry)
			elseif entry.PendingSourceRefresh or #entry.SourceParts == 0 then
				refreshTargetSources(entry)
			end

			local isDead = CONFIG.IgnoreDeadCharacters and entry.Humanoid ~= nil and entry.Humanoid.Health <= 0
			if not isDead then
				local rootPart = findActiveCharacterRoot(model, entry.Humanoid)
				entry.RootPart = rootPart

				if rootPart then
					local rootCF = rootPart.CFrame
					local rootPos = rootCF.Position
					local inRange = entry.IsLocal or not hasCam or ((rootPos - camPos).Magnitude <= maxDist)

					if inRange then
						local vel = rootPart.AssemblyLinearVelocity
						local speed = vel.Magnitude

						if speed >= CONFIG.MinMoveSpeed then
							if shouldSamplePose and #entry.SourceParts > 0 then
								sampleTargetPoseFor20FPS(entry, rootCF)
							end

							local distMoved = if entry.HasLastSpawnPosition
								then (rootPos - entry.LastSpawnPosition).Magnitude
								else math.huge

							if distMoved >= CONFIG.MinSpawnDistance then
								entry.SpawnAccumulator += dt
								if entry.SpawnAccumulator >= CONFIG.SpawnIntervalSeconds then
									entry.SpawnAccumulator %= CONFIG.SpawnIntervalSeconds
									entry.LastSpawnPosition = rootPos
									entry.HasLastSpawnPosition = true

									if currentPhase == nil then
										currentPhase = syncPhaseFromOtherScripts()
									end
									spawnAfterimageGhost(
										entry,
										rootCF,
										vel,
										currentPhase,
										camera,
										camCF,
										camPos,
										viewportSize,
										tanHalfFov,
										aspect
									)
								end
							end
						else
							entry.SpawnAccumulator = CONFIG.SpawnIntervalSeconds * 0.5
						end
					end
				end
			end
		end
	end

	if State.TotalActiveGhosts <= 0 and #State.DrainingSlots == 0 then
		State.FadeAccumulator = 0
		return
	end

	local fadeInterval = 1 / math.max(CONFIG.FadeUpdateFPS, 1)
	State.FadeAccumulator += dt
	local shouldApplyFadeVisuals = State.FadeAccumulator >= fadeInterval
	if shouldApplyFadeVisuals then
		State.FadeAccumulator %= fadeInterval
	end

	local startTrans = CONFIG.StartTransparency
	local opacityMax = 1 - math.clamp(startTrans, 0, 1)
	local fadeInRatio = math.max(CONFIG.FadeInRatio, 0.001)
	local fadeOutStart = CONFIG.FadeOutStartRatio
	local fadeOutSpan = math.max(1 - fadeOutStart, 0.001)
	local minClearance = CONFIG.MinPlayerClearanceStuds
	local clearanceRange = math.max(minClearance - 0.55, 0.01)
	local minCamDist = CONFIG.MinCameraDistanceStuds
	local hardCamDist = CONFIG.HardCameraHideDistanceStuds
	local camRange = math.max(minCamDist - hardCamDist, 0.01)

	-- อัปเดตความจางของเงาบนตัวละครที่ยังอยู่ในฉาก
	for i = 1, targetCount do
		local entry = targetList[i]
		if entry.ActiveCount > 0 then
			local ownerRoot = entry.RootPart
			local hasOwnerPos = ownerRoot ~= nil and ownerRoot.Parent ~= nil
			local ownerPos = if hasOwnerPos then (ownerRoot :: BasePart).Position else Vector3.zero

			local pool = entry.Pool
			for s = 1, #pool do
				local slot = pool[s]
				if slot.Active then
					slot.Elapsed += dt
					local t = slot.Elapsed / slot.Duration

					if t >= 1 then
						parkGhostSlot(slot)
						entry.ActiveCount = math.max(entry.ActiveCount - 1, 0)
						State.TotalActiveGhosts = math.max(State.TotalActiveGhosts - 1, 0)
					elseif shouldApplyFadeVisuals then
						local inFactor = 1
						if t < fadeInRatio then
							local p = t / fadeInRatio
							inFactor = p * p * (3 - 2 * p)
						end

						local outFactor = 1
						if t > fadeOutStart then
							local p = (t - fadeOutStart) / fadeOutSpan
							outFactor = 1 - (p * p * (3 - 2 * p))
						end

						local playerFactor = 1
						if hasOwnerPos and minClearance > 0 then
							local distToOwner = (slot.AnchorPos - ownerPos).Magnitude
							if distToOwner < minClearance then
								playerFactor = math.clamp((distToOwner - 0.55) / clearanceRange, 0, 1)
							end
						end

						local camFactor = 1
						if hasCam and minCamDist > 0 then
							local distToCam = (slot.AnchorPos - camPos).Magnitude
							if distToCam < minCamDist then
								camFactor = math.clamp((distToCam - hardCamDist) / camRange, 0, 1)
							end
						end

						local finalOpacity = opacityMax * inFactor * outFactor * playerFactor * camFactor
						local currentTrans = math.clamp(1 - finalOpacity, 0, 1)

						if math.abs(currentTrans - slot.LastTransparency) >= 0.012 then
							slot.LastTransparency = currentTrans
							local links = slot.Parts
							for j = 1, #links do
								local link = links[j]
								if not link.IsHidden and link.LastTransparency ~= currentTrans then
									link.LastTransparency = currentTrans
									link.Clone.Transparency = currentTrans
								end
							end
						end
					end
				end
			end
		end
	end

	-- จางเงาที่เหลือค้างจากร่างเดิมหลังตาย/รีสปาวน์จนหายไปเองอย่างนุ่มนวล
	local draining = State.DrainingSlots
	for idx = #draining, 1, -1 do
		local slot = draining[idx]
		slot.Elapsed += dt
		local t = slot.Elapsed / slot.Duration

		if t >= 1 or slot.Model == nil or slot.Model.Parent == nil then
			State.TotalActiveGhosts = math.max(State.TotalActiveGhosts - 1, 0)
			if slot.Model then
				pcall(function()
					slot.Model:Destroy()
				end)
			end
			table.remove(draining, idx)
		elseif shouldApplyFadeVisuals then
			local p = math.clamp(t, 0, 1)
			local outFactor = 1 - (p * p * (3 - 2 * p))
			local currentTrans = math.clamp(1 - opacityMax * outFactor, 0, 1)

			if math.abs(currentTrans - slot.LastTransparency) >= 0.012 then
				slot.LastTransparency = currentTrans
				local links = slot.Parts
				for j = 1, #links do
					local link = links[j]
					if not link.IsHidden and link.LastTransparency ~= currentTrans then
						link.LastTransparency = currentTrans
						link.Clone.Transparency = currentTrans
					end
				end
			end
		end
	end
end

local function cleanupAll()
	State.IsRunning = false

	pcall(function()
		RunService:UnbindFromRenderStep(RENDER_STEP_NAME)
	end)

	disconnectFolderConnections()

	for i = 1, #State.GlobalConns do
		State.GlobalConns[i]:Disconnect()
	end
	table.clear(State.GlobalConns)

	for plr in pairs(State.PlayerConns) do
		unwatchPlayer(plr)
	end

	if State.DestroyingConn then
		State.DestroyingConn:Disconnect()
		State.DestroyingConn = nil
	end

	for _, entry in pairs(State.TargetsByModel) do
		destroyTargetEntry(entry)
	end
	table.clear(State.TargetsByModel)
	table.clear(State.TargetList)

	for i = 1, #State.DrainingSlots do
		local slot = State.DrainingSlots[i]
		if slot.Model then
			pcall(function()
				slot.Model:Destroy()
			end)
		end
	end
	table.clear(State.DrainingSlots)
	State.TotalActiveGhosts = 0

	if State.StorageFolder then
		pcall(function()
			State.StorageFolder:Destroy()
		end)
		State.StorageFolder = nil
	end
end

local function startSystem()
	cleanupExistingDuplicates()

	if State.IsRunning then
		return
	end

	State.IsRunning = true

	local globalTable = _G :: { [string]: any }
	globalTable[GLOBAL_CLEANUP_KEY] = cleanupAll

	local sharedTable = shared :: { [string]: any }
	sharedTable[GLOBAL_CLEANUP_KEY] = cleanupAll

	local sharedClock = globalTable[FALLBACK_CLOCK_KEY]
	if type(sharedClock) == "number" then
		State.FallbackEpoch = sharedClock
	else
		local now = os.clock()
		globalTable[FALLBACK_CLOCK_KEY] = now
		State.FallbackEpoch = now
	end

	ensureStorageFolder()

	table.insert(
		State.GlobalConns,
		workspace.ChildAdded:Connect(function(child: Instance)
			if
				child.Name == CONFIG.AlicesFolderName
				or child.Name == CONFIG.TeachersFolderName
				or child.Name == CONFIG.StudentsFolderName
			then
				State.PendingFolderRebind = true
			end
		end)
	)
	table.insert(
		State.GlobalConns,
		workspace.ChildRemoved:Connect(function(child: Instance)
			if
				child.Name == CONFIG.AlicesFolderName
				or child.Name == CONFIG.TeachersFolderName
				or child.Name == CONFIG.StudentsFolderName
			then
				State.PendingFolderRebind = true
			end
		end)
	)

	table.insert(
		State.GlobalConns,
		Teams.ChildAdded:Connect(function(child: Instance)
			if child.Name == CONFIG.TeacherTeamName then
				State.PendingTargetScan = true
			end
		end)
	)
	table.insert(
		State.GlobalConns,
		Teams.ChildRemoved:Connect(function(child: Instance)
			if child.Name == CONFIG.TeacherTeamName then
				State.PendingTargetScan = true
			end
		end)
	)

	for _, plr in ipairs(Players:GetPlayers()) do
		watchPlayer(plr)
	end
	table.insert(
		State.GlobalConns,
		Players.PlayerAdded:Connect(function(plr: Player)
			watchPlayer(plr)
			State.PendingTargetScan = true
		end)
	)
	table.insert(
		State.GlobalConns,
		Players.PlayerRemoving:Connect(function(plr: Player)
			unwatchPlayer(plr)
			State.PendingTargetScan = true
		end)
	)

	bindTrackedFolders()
	syncTargets()

	RunService:BindToRenderStep(RENDER_STEP_NAME, Enum.RenderPriority.Last.Value + 3, onRenderStep)

	if currentScript then
		State.DestroyingConn = currentScript.Destroying:Connect(cleanupAll)
	end
end

startSystem()