ผlocal Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Teams = game:GetService("Teams")

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui") :: PlayerGui
local currentScript: Instance? = script

local SCREEN_GUI_NAME = "TeacherAliceViewportOutlineGui"
local RENDER_STEP_NAME = "TeacherAliceViewportOutlineRender"
local RESTORE_STEP_NAME = "TeacherAliceViewportOutlineRestore"
local GLOBAL_CLEANUP_KEY = "__TeacherAliceViewportOutlineCleanup__"
local SYSTEM_ATTRIBUTE_KEY = "TeacherAliceViewportOutlineSystem"

local SYNC_OUTLINE_GUI_NAME = "LockerRainbowOutlineGui"
local SYNC_PHASE_ATTRIBUTE = "SwipePhase"
local SYNC_BEACON_NAME = "_PhaseSyncBeacon"
local SYNC_BEACON_DIAG_NAME = "BeaconEdge_3"
local SYNC_BEACON_MIN_X = 2
local SYNC_BEACON_MIN_Y = 2
local SYNC_BEACON_SPAN = 20
local SYNC_BEACON_THICKNESS = 2

local IGNORED_CHARACTER_PARTS: { [string]: boolean } = {
	HumanoidRootPart = true,
}

local OUTLINE_ALLOWED_CLASSES: { [string]: boolean } = {
	SpecialMesh = true,
	BlockMesh = true,
	CylinderMesh = true,
}

local MASK_ALLOWED_CLASSES: { [string]: boolean } = {
	SpecialMesh = true,
	BlockMesh = true,
	CylinderMesh = true,
	SurfaceAppearance = true,
	Decal = true,
	Texture = true,
}

local CONFIG = {
	-- โฟลเดอร์เป้าหมายใน workspace และทีมครูใน Teams
	AlicesFolderName = "Alices",
	TeachersFolderName = "Teachers",
	StudentsFolderName = "Students",
	TeacherTeamName = "Teachers",

	-- สีไล่ระดับซิงค์กับ LockerRainbowOutlineGui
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

	-- ครอบคลุมทั้งตัว, ของแต่ง/ชิ้นส่วนย่อย, และของที่ถือ
	IncludeBody = true,
	IncludeAccessoriesAndExtras = true,
	IncludeEquippedTools = true,
	IgnoreDeadCharacters = false,

	-- โหมด 20 FPS เหมือนกันทุกตัว
	TargetBodyFPS = 20,
	-- true = ตัวเราเองตอนเป็น Alice/ครู จะสเต็ปท่าแขนขาที่ 20 FPS แต่มุมกล้อง First-Person ไม่หลุดจอ
	-- false = สเต็ปตำแหน่งโลก 20 FPS เหมือนตัวอื่นเป๊ะ
	LocalTargetPoseOnly = true,

	-- ซ่อนตัวละครจริงแบบสมบูรณ์ให้เห็นเฉพาะตัวที่เรนเดอร์
	HideRealCharacter = true,
	HideRealCharacterShadows = true,
	HideRealCharacterHighlights = true,

	-- 0 = ซิงค์กล้อง 60 FPS เต็ม (ปรับเป็น 30 ได้ถ้าอยากลดภาระการ์ดจอเพิ่ม)
	ViewportRenderFPS = 0,

	-- ความหนาเส้นขอบเท่าไฮไลท์ตัวเรา
	ReferenceThicknessStuds = 0.14,
	MinOutlineThicknessPx = 3.8,
	MaxOutlineThicknessPx = 7.6,

	-- จูน Optimization เหมือนไฮไลท์ตัวเรา
	BodyOutlineRingSamples = 5,
	ExtraOutlineRingSamples = 4,
	MinToolOutlinePartSize = 0.08,
	ParkDelaySeconds = 0.2,
	CharacterFrustumPaddingStuds = 7.5,

	-- การไล่สีเท่าไฮไลท์ตัวเรา
	ScreenGradientCycles = 2.0,
	GradientKeypointCount = 10,
	GradientUpdateFPS = 20,
	RainbowSwipeSpeed = 0.45,
	HorizontalRainbowCycles = 0.85,
	VerticalRainbowCycles = 0.65,

	-- แสงโมเดลสว่างเท่าไฮไลท์ตัวเรา
	MaskBrightnessMultiplier = 1.35,
	MaskMinAmbient = 0.50,
	MaskMinLightColor = 0.75,
	UseCameraFillLight = true,

	PartTransparencyThreshold = 0.99,
	ToolTransparencyThreshold = 0.65,

	-- เปิดมองทะลุกำแพง (false = เห็นทะลุกำแพงตลอด + ไม่ยิง Raycast)
	EnableWallOcclusion = false,
	OcclusionSkipDistanceStuds = 2.5,
	WallOcclusionTransparencyThreshold = 0.95,
	MaxOcclusionRaySteps = 4,

	NearClipZ = 0.15,
	LightAuditIntervalSeconds = 0.5,
	TargetAuditIntervalSeconds = 2.5,
	DisplayOrder = 100,
}

local function buildRingDirections(sampleCount: number, angleOffsetRad: number): { Vector2 }
	local count = math.clamp(math.floor(sampleCount), 4, 12)
	local dirs: { Vector2 } = table.create(count)
	for i = 1, count do
		local angle = angleOffsetRad + (i - 1) * (math.pi * 2 / count)
		dirs[i] = Vector2.new(math.cos(angle), math.sin(angle))
	end
	return dirs
end

local BODY_RING_DIRS: { Vector2 } = buildRingDirections(CONFIG.BodyOutlineRingSamples, 0)
local EXTRA_RING_DIRS: { Vector2 } = buildRingDirections(CONFIG.ExtraOutlineRingSamples, math.pi * 0.25)
local FAR_CFRAME = CFrame.new(0, -1e6, 0)

type SavedRealPartState = {
	CastShadow: boolean,
	LocalMod: number,
}

type VisualPartRecord = {
	Original: BasePart,
	MaskClone: BasePart,
	MaskParent: Instance,
	CanParkMask: boolean,
	MaskParked: boolean,
	OutlineClones: { BasePart },
	OutlinesParked: boolean,
	UseBodyRing: boolean,
	IsTool: boolean,
	WasVisible: boolean,
	HiddenDuration: number,
	HasSampledPose: boolean,
	CachedOccluded: boolean,
	SampledLocalCF: CFrame,
	SampledWorldCF: CFrame,
	SampledSize: Vector3,
	LastRenderCF: CFrame,
	LastOutlineRadius: number,
	LastMaskTransparency: number,
	LastMaskColor: Color3,
	LastSize: Vector3,
}

type TargetRecord = {
	Model: Model,
	RootPart: BasePart?,
	Humanoid: Humanoid?,
	MaskModel: Model,
	MaskHumanoid: Humanoid?,
	ExtraMaskFolder: Folder,
	AppearanceClones: { Instance },
	PartRecords: { VisualPartRecord },
	AllRealParts: { BasePart },
	SavedRealParts: { [BasePart]: SavedRealPartState },
	SavedRealHighlights: { [Highlight]: boolean },
	RealHiddenActive: boolean,
	OcclusionRayParams: RaycastParams?,
	OcclusionBaseIgnore: { Instance },
	DescAddedConn: RBXScriptConnection?,
	DescRemovingConn: RBXScriptConnection?,
	AncestryConn: RBXScriptConnection?,
	PendingRebuild: boolean,
}

local State = {
	ScreenGui = nil :: ScreenGui?,
	OutlineGroup = nil :: CanvasGroup?,
	OutlineGradient = nil :: UIGradient?,
	OutlineViewport = nil :: ViewportFrame?,
	MaskViewport = nil :: ViewportFrame?,
	OutlineFolder = nil :: Folder?,
	MasksRootFolder = nil :: Folder?,
	ViewportCamera = nil :: Camera?,

	CachedSyncGui = nil :: ScreenGui?,
	TargetsByModel = {} :: { [Model]: TargetRecord },
	TargetList = {} :: { TargetRecord },
	TargetIdCounter = 0,

	FolderConns = {} :: { RBXScriptConnection },
	PlayerConns = {} :: { [Player]: { RBXScriptConnection } },
	GlobalConns = {} :: { RBXScriptConnection },
	EnforceSteppedConn = nil :: RBXScriptConnection?,
	DestroyingConn = nil :: RBXScriptConnection?,

	-- สำหรับคืนค่า LocalTransparencyModifier ของตัวเราเองก่อน Camera รัน
	LocalHiddenParts = {} :: { BasePart },
	LocalHiddenMods = {} :: { number },
	LocalHiddenCount = 0,

	-- ลิสต์ชิ้นส่วนของเป้าหมายอื่นที่ต้องคงซ่อนไว้ใน RenderStepped
	PersistentHiddenParts = {} :: { BasePart },
	PersistentHiddenDirty = false,

	WorldRingDirsBody = table.create(#BODY_RING_DIRS, Vector3.zero) :: { Vector3 },
	WorldRingDirsExtra = table.create(#EXTRA_RING_DIRS, Vector3.zero) :: { Vector3 },

	LastFov = -1,
	LastViewportX = -1,
	LastViewportY = -1,
	CachedTanHalfFov = 0,
	CachedAspect = 1,
	CachedFocalLength = 1,
	LastOutlineRight = Vector3.zero,
	LastOutlineUp = Vector3.zero,
	LastLightDir = Vector3.zero,
	LastAnyVisible = false,

	PendingFolderRebind = false,
	PendingTargetScan = true,

	SwipePhase = 0,
	PoseAccumulator = 0,
	GradientAccumulator = 0,
	ViewportCamAccumulator = 0,
	LightAuditAccumulator = 0,
	TargetAuditAccumulator = 0,
	IsRunning = false,
}

local function restoreLocalHiddenTransparency()
	local count = State.LocalHiddenCount
	if count == 0 then
		return
	end

	local parts = State.LocalHiddenParts
	local mods = State.LocalHiddenMods
	for i = 1, count do
		local part = parts[i]
		if part.Parent ~= nil then
			part.LocalTransparencyModifier = mods[i]
		end
	end

	table.clear(parts)
	table.clear(mods)
	State.LocalHiddenCount = 0
end

local function rebuildPersistentHiddenCache()
	State.PersistentHiddenDirty = false
	local list = State.PersistentHiddenParts
	table.clear(list)

	if not CONFIG.HideRealCharacter then
		return
	end

	local localChar = localPlayer.Character
	local targets = State.TargetList
	for i = 1, #targets do
		local target = targets[i]
		if target.RealHiddenActive and target.Model ~= localChar then
			local realParts = target.AllRealParts
			for j = 1, #realParts do
				table.insert(list, realParts[j])
			end
		end
	end
end

local function enforceHiddenRealParts()
	if not State.IsRunning or not CONFIG.HideRealCharacter then
		return
	end

	if State.PersistentHiddenDirty then
		rebuildPersistentHiddenCache()
	end

	-- คุมไม่ให้สคริปต์อื่นเปิดตัวจริงของเป้าหมายอื่นกลับมา
	local persist = State.PersistentHiddenParts
	for i = 1, #persist do
		local part = persist[i]
		if part.Parent ~= nil then
			if part.LocalTransparencyModifier ~= 1 then
				part.LocalTransparencyModifier = 1
			end
			if CONFIG.HideRealCharacterShadows and part.CastShadow then
				part.CastShadow = false
			end
		end
	end

	-- คุมไม่ให้สคริปต์อื่นเปิดตัวจริงของเราเองกลับมาในเฟรมนี้
	local localCount = State.LocalHiddenCount
	if localCount > 0 then
		local localParts = State.LocalHiddenParts
		for i = 1, localCount do
			local part = localParts[i]
			if part.Parent ~= nil and part.LocalTransparencyModifier ~= 1 then
				part.LocalTransparencyModifier = 1
			end
		end
	end
end

local function hideSingleRealPart(target: TargetRecord, part: BasePart, isLocal: boolean)
	if not CONFIG.HideRealCharacter then
		return
	end

	local saved = target.SavedRealParts[part]
	if not saved then
		saved = {
			CastShadow = part.CastShadow,
			LocalMod = part.LocalTransparencyModifier,
		}
		target.SavedRealParts[part] = saved
	end

	if CONFIG.HideRealCharacterShadows and part.CastShadow then
		part.CastShadow = false
	end

	if not isLocal then
		if part.LocalTransparencyModifier ~= 1 then
			part.LocalTransparencyModifier = 1
		end
	end
end

local function restoreSingleRealPart(target: TargetRecord, part: BasePart)
	local saved = target.SavedRealParts[part]
	if not saved then
		return
	end

	if part.Parent ~= nil then
		if CONFIG.HideRealCharacterShadows then
			part.CastShadow = saved.CastShadow
		end
		part.LocalTransparencyModifier = saved.LocalMod
	end
	target.SavedRealParts[part] = nil
end

local function restoreAllRealVisualsForTarget(target: TargetRecord)
	if target.RealHiddenActive then
		target.RealHiddenActive = false
		State.PersistentHiddenDirty = true
	end

	for part, saved in pairs(target.SavedRealParts) do
		if part.Parent ~= nil then
			if CONFIG.HideRealCharacterShadows then
				part.CastShadow = saved.CastShadow
			end
			part.LocalTransparencyModifier = saved.LocalMod
		end
	end
	table.clear(target.SavedRealParts)

	for hl, wasEnabled in pairs(target.SavedRealHighlights) do
		if hl.Parent ~= nil then
			hl.Enabled = wasEnabled
		end
	end
	table.clear(target.SavedRealHighlights)
end

local function applyRealHideForTarget(target: TargetRecord, isLocal: boolean)
	if not CONFIG.HideRealCharacter then
		return
	end

	if not target.RealHiddenActive then
		target.RealHiddenActive = true
		State.PersistentHiddenDirty = true
	end

	local realParts = target.AllRealParts
	for i = 1, #realParts do
		local part = realParts[i]
		if part.Parent ~= nil then
			hideSingleRealPart(target, part, isLocal)
		end
	end

	if CONFIG.HideRealCharacterHighlights then
		for hl in pairs(target.SavedRealHighlights) do
			if hl.Parent ~= nil and hl.Enabled then
				hl.Enabled = false
			end
		end
	end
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

	for _, stepName in ipairs({ RENDER_STEP_NAME, RESTORE_STEP_NAME }) do
		pcall(function()
			RunService:UnbindFromRenderStep(stepName)
		end)
	end

	for _, guiChild in ipairs(playerGui:GetChildren()) do
		if guiChild.Name == SCREEN_GUI_NAME or guiChild:GetAttribute(SYSTEM_ATTRIBUTE_KEY) == true then
			pcall(function()
				guiChild:Destroy()
			end)
		end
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

local function ensureGui()
	if
		State.ScreenGui
		and State.ScreenGui.Parent
		and State.OutlineGroup
		and State.OutlineViewport
		and State.MaskViewport
		and State.OutlineFolder
		and State.MasksRootFolder
	then
		return
	end

	local existingGui = playerGui:FindFirstChild(SCREEN_GUI_NAME)
	if existingGui then
		existingGui:Destroy()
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

	local activeCam: Camera? = workspace.CurrentCamera
	if CONFIG.ViewportRenderFPS > 0 then
		local vpCam = Instance.new("Camera")
		vpCam.Name = "TeacherAliceViewportCamera"
		if activeCam then
			vpCam.CFrame = activeCam.CFrame
			vpCam.FieldOfView = activeCam.FieldOfView
		end
		vpCam.Parent = screenGui
		State.ViewportCamera = vpCam
		activeCam = vpCam
	else
		State.ViewportCamera = nil
	end

	local outlineGroup = Instance.new("CanvasGroup")
	outlineGroup.Name = "OutlineGroup"
	outlineGroup.Size = UDim2.fromScale(1, 1)
	outlineGroup.Position = UDim2.fromScale(0, 0)
	outlineGroup.BackgroundTransparency = 1
	outlineGroup.BorderSizePixel = 0
	outlineGroup.GroupColor3 = Color3.new(1, 1, 1)
	outlineGroup.GroupTransparency = 0
	outlineGroup.ZIndex = 1
	outlineGroup.Visible = false
	outlineGroup.Parent = screenGui

	local outlineGradient = Instance.new("UIGradient")
	outlineGradient.Rotation = math.deg(math.atan2(CONFIG.VerticalRainbowCycles, CONFIG.HorizontalRainbowCycles))
	outlineGradient.Parent = outlineGroup

	local outlineViewport = Instance.new("ViewportFrame")
	outlineViewport.Name = "OutlineViewport"
	outlineViewport.Size = UDim2.fromScale(1, 1)
	outlineViewport.Position = UDim2.fromScale(0, 0)
	outlineViewport.BackgroundTransparency = 1
	outlineViewport.BorderSizePixel = 0
	outlineViewport.Ambient = Color3.new(1, 1, 1)
	outlineViewport.LightColor = Color3.new(1, 1, 1)
	outlineViewport.LightDirection = Vector3.new(0, 0, 0)
	outlineViewport.CurrentCamera = activeCam
	outlineViewport.Parent = outlineGroup

	local outlineFolder = Instance.new("Folder")
	outlineFolder.Name = "OutlineClones"
	outlineFolder.Parent = outlineViewport

	local maskViewport = Instance.new("ViewportFrame")
	maskViewport.Name = "MaskViewport"
	maskViewport.Size = UDim2.fromScale(1, 1)
	maskViewport.Position = UDim2.fromScale(0, 0)
	maskViewport.BackgroundTransparency = 1
	maskViewport.BorderSizePixel = 0
	maskViewport.ZIndex = 2
	maskViewport.Visible = false
	maskViewport.CurrentCamera = activeCam
	maskViewport.Parent = screenGui

	local masksRootFolder = Instance.new("Folder")
	masksRootFolder.Name = "TargetMasks"
	masksRootFolder.Parent = maskViewport

	State.ScreenGui = screenGui
	State.OutlineGroup = outlineGroup
	State.OutlineGradient = outlineGradient
	State.OutlineViewport = outlineViewport
	State.MaskViewport = maskViewport
	State.OutlineFolder = outlineFolder
	State.MasksRootFolder = masksRootFolder
	State.LastAnyVisible = false
end

local function setGuiVisible(visible: boolean)
	if visible == State.LastAnyVisible then
		return
	end
	State.LastAnyVisible = visible
	if State.OutlineGroup then
		State.OutlineGroup.Visible = visible
	end
	if State.MaskViewport then
		State.MaskViewport.Visible = visible
	end
end

local function findSyncOutlineGui(): ScreenGui?
	local cached = State.CachedSyncGui
	if cached and cached.Parent ~= nil then
		return cached
	end

	local foundGui = playerGui:FindFirstChild(SYNC_OUTLINE_GUI_NAME)
	if foundGui and foundGui:IsA("ScreenGui") then
		State.CachedSyncGui = foundGui
		return foundGui
	end

	local ok, coreGui = pcall(function()
		return game:GetService("CoreGui")
	end)
	if ok and coreGui then
		local foundOk, coreFound = pcall(function()
			return coreGui:FindFirstChild(SYNC_OUTLINE_GUI_NAME)
		end)
		if foundOk and coreFound and coreFound:IsA("ScreenGui") then
			State.CachedSyncGui = coreFound
			return coreFound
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

local function syncPhaseFromOtherScripts(deltaTime: number): number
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

	State.SwipePhase = (State.SwipePhase + deltaTime * CONFIG.RainbowSwipeSpeed) % 1
	return State.SwipePhase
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

local function updateOutlineGradient(swipePhase: number)
	local gradient = State.OutlineGradient
	if not gradient then
		return
	end

	local count = math.clamp(CONFIG.GradientKeypointCount, 2, 20)
	local keypoints: { ColorSequenceKeypoint } = table.create(count)
	local invDiv = 1 / (count - 1)
	local cycles = CONFIG.ScreenGradientCycles

	for i = 1, count do
		local u = if i == 1 then 0 elseif i == count then 1 else (i - 1) * invDiv
		local hue = (u * cycles - swipePhase) % 1
		if hue < 0 then
			hue += 1
		elseif hue >= 1 then
			hue -= 1
		end
		keypoints[i] = ColorSequenceKeypoint.new(u, sampleGradientColor(hue))
	end

	gradient.Color = ColorSequence.new(keypoints)
end

local function syncMaskAmbientAndColor()
	local maskViewport = State.MaskViewport
	if not maskViewport then
		return
	end

	local rawBrightness = math.clamp(Lighting.Brightness, 0.4, 3) * CONFIG.MaskBrightnessMultiplier
	local baseAmbient = Lighting.Ambient:Lerp(Lighting.OutdoorAmbient, 0.5)
	local minAmb = CONFIG.MaskMinAmbient

	maskViewport.Ambient = Color3.new(
		math.clamp(math.max(baseAmbient.R * rawBrightness, minAmb), 0, 1),
		math.clamp(math.max(baseAmbient.G * rawBrightness, minAmb), 0, 1),
		math.clamp(math.max(baseAmbient.B * rawBrightness, minAmb), 0, 1)
	)

	local shift = Lighting.ColorShift_Top
	local minLight = CONFIG.MaskMinLightColor
	maskViewport.LightColor = Color3.new(
		math.clamp(math.max((0.75 + shift.R * 0.25) * rawBrightness, minLight), 0, 1),
		math.clamp(math.max((0.75 + shift.G * 0.25) * rawBrightness, minLight), 0, 1),
		math.clamp(math.max((0.75 + shift.B * 0.25) * rawBrightness, minLight), 0, 1)
	)

	if not CONFIG.UseCameraFillLight then
		maskViewport.LightDirection = -Lighting:GetSunDirection()
	end
end

local function syncMaskLightDirection(camCF: CFrame)
	if not CONFIG.UseCameraFillLight then
		return
	end
	local maskViewport = State.MaskViewport
	if not maskViewport then
		return
	end

	local fillDir = camCF.LookVector - camCF.UpVector * 0.45 - camCF.RightVector * 0.25
	local mag = fillDir.Magnitude
	if mag > 1e-4 then
		local unitDir = fillDir / mag
		if State.LastLightDir:Dot(unitDir) < 0.9975 then
			State.LastLightDir = unitDir
			maskViewport.LightDirection = unitDir
		end
	end
end

local function stripDescendants(part: BasePart, allowedClasses: { [string]: boolean }, clearTexture: boolean)
	for _, desc in ipairs(part:GetDescendants()) do
		if desc.Parent ~= nil then
			if allowedClasses[desc.ClassName] then
				if clearTexture and desc:IsA("SpecialMesh") then
					desc.TextureId = ""
					desc.VertexColor = Vector3.new(1, 1, 1)
				end
			else
				desc:Destroy()
			end
		end
	end
end

local function createOutlinePartClone(original: BasePart, suffix: string): BasePart?
	local cloned = safeClone(original)
	if not cloned or not cloned:IsA("BasePart") then
		if cloned then
			cloned:Destroy()
		end
		return nil
	end

	stripDescendants(cloned, OUTLINE_ALLOWED_CLASSES, true)

	cloned.Name = original.Name .. "_O" .. suffix
	cloned.Anchored = true
	cloned.CanCollide = false
	cloned.CanTouch = false
	cloned.CanQuery = false
	cloned.CastShadow = false
	cloned.Massless = true
	cloned.Material = Enum.Material.Neon
	cloned.Color = Color3.new(1, 1, 1)
	cloned.Reflectance = 0
	cloned.Transparency = 0

	if cloned:IsA("MeshPart") then
		pcall(function()
			cloned.TextureID = ""
		end)
	end

	cloned.Parent = nil
	return cloned
end

local function createMaskPartClone(original: BasePart, parentInstance: Instance, startParked: boolean): BasePart?
	local cloned = safeClone(original)
	if not cloned or not cloned:IsA("BasePart") then
		if cloned then
			cloned:Destroy()
		end
		return nil
	end

	stripDescendants(cloned, MASK_ALLOWED_CLASSES, false)

	cloned.Name = original.Name
	cloned.Anchored = true
	cloned.CanCollide = false
	cloned.CanTouch = false
	cloned.CanQuery = false
	cloned.CastShadow = false
	cloned.Massless = true
	cloned.Transparency = 1
	cloned.Parent = if startParked then nil else parentInstance
	return cloned
end

local function createVisualRecord(
	origPart: BasePart,
	maskParent: Instance,
	canParkMask: boolean,
	useBodyRing: boolean,
	isTool: boolean
): VisualPartRecord?
	local maskClone = createMaskPartClone(origPart, maskParent, canParkMask)
	if not maskClone then
		return nil
	end

	local origSize = origPart.Size
	local skipOutline = isTool and origSize.Magnitude < CONFIG.MinToolOutlinePartSize
	local sampleCount = if useBodyRing then #BODY_RING_DIRS else #EXTRA_RING_DIRS

	local outlineClones: { BasePart } = {}
	if not skipOutline then
		for dirIdx = 1, sampleCount do
			local clonePart = createOutlinePartClone(origPart, tostring(dirIdx))
			if clonePart then
				table.insert(outlineClones, clonePart)
			end
		end
	end

	return {
		Original = origPart,
		MaskClone = maskClone,
		MaskParent = maskParent,
		CanParkMask = canParkMask,
		MaskParked = canParkMask,
		OutlineClones = outlineClones,
		OutlinesParked = true,
		UseBodyRing = useBodyRing,
		IsTool = isTool,
		WasVisible = false,
		HiddenDuration = CONFIG.ParkDelaySeconds,
		HasSampledPose = false,
		CachedOccluded = false,
		SampledLocalCF = CFrame.identity,
		SampledWorldCF = origPart.CFrame,
		SampledSize = origSize,
		LastRenderCF = FAR_CFRAME,
		LastOutlineRadius = -1,
		LastMaskTransparency = 1,
		LastMaskColor = origPart.Color,
		LastSize = origSize,
	}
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

local function findCharacterRoot(model: Model): BasePart?
	local hrp = model:FindFirstChild("HumanoidRootPart")
	if hrp and hrp:IsA("BasePart") then
		return hrp
	end
	if model.PrimaryPart then
		return model.PrimaryPart
	end
	for _, name in ipairs({ "UpperTorso", "Torso", "Head" }) do
		local part = model:FindFirstChild(name)
		if part and part:IsA("BasePart") then
			return part
		end
	end
	return model:FindFirstChildWhichIsA("BasePart", true)
end

local function clearTargetPartRecords(target: TargetRecord)
	local records = target.PartRecords
	for i = 1, #records do
		local rec = records[i]
		if rec.MaskClone then
			rec.MaskClone:Destroy()
		end
		local outlines = rec.OutlineClones
		for j = 1, #outlines do
			outlines[j]:Destroy()
		end
	end
	table.clear(records)
	table.clear(target.AllRealParts)

	for i = 1, #target.AppearanceClones do
		target.AppearanceClones[i]:Destroy()
	end
	table.clear(target.AppearanceClones)

	if target.MaskHumanoid then
		target.MaskHumanoid:Destroy()
		target.MaskHumanoid = nil
	end
end

local function rebuildTargetVisuals(target: TargetRecord)
	clearTargetPartRecords(target)

	local model = target.Model
	if not model or not model:IsDescendantOf(workspace) then
		return
	end

	target.RootPart = findCharacterRoot(model)
	local origHumanoid = model:FindFirstChildOfClass("Humanoid")
	target.Humanoid = origHumanoid

	local maskModel = target.MaskModel
	local extraMaskFolder = target.ExtraMaskFolder
	local isLocal = (localPlayer.Character ~= nil and model == localPlayer.Character)

	local needsMaskHumanoid = false
	for _, child in ipairs(model:GetChildren()) do
		local isClothing = child:IsA("Shirt") or child:IsA("Pants") or child:IsA("ShirtGraphic")
		if isClothing or child:IsA("BodyColors") then
			if isClothing then
				needsMaskHumanoid = true
			end
			local clonedApp = safeClone(child)
			if clonedApp then
				clonedApp.Parent = maskModel
				table.insert(target.AppearanceClones, clonedApp)
			end
		end
	end

	if needsMaskHumanoid then
		local maskHumanoid = Instance.new("Humanoid")
		maskHumanoid.Name = "MaskHumanoid"
		maskHumanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		maskHumanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
		maskHumanoid.NameDisplayDistance = 0
		maskHumanoid.HealthDisplayDistance = 0
		maskHumanoid.AutoRotate = false
		maskHumanoid.PlatformStand = true
		maskHumanoid.EvaluateStateMachine = false
		maskHumanoid.BreakJointsOnDeath = false
		if origHumanoid then
			local targetRigType = origHumanoid.RigType
			pcall(function()
				maskHumanoid.RigType = targetRigType
			end)
		end
		maskHumanoid.Parent = maskModel
		target.MaskHumanoid = maskHumanoid
	end

	local currentPartSet: { [BasePart]: boolean } = {}
	local currentHighlightSet: { [Highlight]: boolean } = {}

	for _, desc in ipairs(model:GetDescendants()) do
		if desc:IsA("BasePart") then
			currentPartSet[desc] = true
			table.insert(target.AllRealParts, desc)

			if not IGNORED_CHARACTER_PARTS[desc.Name] then
				local inTool = isInsideTool(desc, model)
				if inTool then
					if CONFIG.IncludeEquippedTools then
						local rec = createVisualRecord(desc, extraMaskFolder, true, false, true)
						if rec then
							table.insert(target.PartRecords, rec)
						end
					end
				elseif desc.Parent == model then
					if CONFIG.IncludeBody then
						local rec = createVisualRecord(desc, maskModel, not needsMaskHumanoid, true, false)
						if rec then
							table.insert(target.PartRecords, rec)
						end
					end
				else
					if CONFIG.IncludeAccessoriesAndExtras then
						local rec = createVisualRecord(desc, extraMaskFolder, true, false, false)
						if rec then
							table.insert(target.PartRecords, rec)
						end
					end
				end
			end
		elseif CONFIG.HideRealCharacterHighlights and desc:IsA("Highlight") then
			currentHighlightSet[desc] = true
			if target.SavedRealHighlights[desc] == nil then
				target.SavedRealHighlights[desc] = desc.Enabled
			end
		end
	end

	-- คืนค่าชิ้นส่วนที่ถูกถอดออกจากตัวละคร (เช่น Tool ที่เก็บเข้ากระเป๋า)
	for savedPart in pairs(target.SavedRealParts) do
		if not currentPartSet[savedPart] then
			restoreSingleRealPart(target, savedPart)
		end
	end
	for savedHl, wasEnabled in pairs(target.SavedRealHighlights) do
		if not currentHighlightSet[savedHl] then
			if savedHl.Parent ~= nil then
				savedHl.Enabled = wasEnabled
			end
			target.SavedRealHighlights[savedHl] = nil
		end
	end

	-- ซ่อนตัวละครจริงทันทีที่สร้างเสร็จ
	if CONFIG.HideRealCharacter then
		local isDead = CONFIG.IgnoreDeadCharacters and origHumanoid ~= nil and origHumanoid.Health <= 0
		if not isDead then
			applyRealHideForTarget(target, isLocal)
		else
			restoreAllRealVisualsForTarget(target)
		end
	end

	State.PersistentHiddenDirty = true
end

local function createTargetRecord(model: Model): TargetRecord?
	ensureGui()
	local masksRoot = State.MasksRootFolder
	if not masksRoot then
		return nil
	end

	State.TargetIdCounter += 1
	local idSuffix = tostring(State.TargetIdCounter)

	local maskModel = Instance.new("Model")
	maskModel.Name = "TargetMask_" .. idSuffix
	maskModel.Parent = masksRoot

	local extraMaskFolder = Instance.new("Folder")
	extraMaskFolder.Name = "TargetExtra_" .. idSuffix
	extraMaskFolder.Parent = masksRoot

	local rayParams: RaycastParams? = nil
	local baseIgnore: { Instance } = {}
	if CONFIG.EnableWallOcclusion then
		local rp = RaycastParams.new()
		rp.FilterType = Enum.RaycastFilterType.Exclude
		rp.IgnoreWater = true
		baseIgnore = { model }
		if localPlayer.Character and localPlayer.Character ~= model then
			table.insert(baseIgnore, localPlayer.Character)
		end
		rp.FilterDescendantsInstances = baseIgnore
		rayParams = rp
	end

	local target: TargetRecord = {
		Model = model,
		RootPart = findCharacterRoot(model),
		Humanoid = model:FindFirstChildOfClass("Humanoid"),
		MaskModel = maskModel,
		MaskHumanoid = nil,
		ExtraMaskFolder = extraMaskFolder,
		AppearanceClones = {},
		PartRecords = {},
		AllRealParts = {},
		SavedRealParts = {},
		SavedRealHighlights = {},
		RealHiddenActive = false,
		OcclusionRayParams = rayParams,
		OcclusionBaseIgnore = baseIgnore,
		DescAddedConn = nil,
		DescRemovingConn = nil,
		AncestryConn = nil,
		PendingRebuild = false,
	}

	rebuildTargetVisuals(target)

	target.DescAddedConn = model.DescendantAdded:Connect(function(desc: Instance)
		if desc:IsA("BasePart") then
			local isLocal = (localPlayer.Character ~= nil and model == localPlayer.Character)
			if target.RealHiddenActive and CONFIG.HideRealCharacter then
				hideSingleRealPart(target, desc, isLocal)
				table.insert(target.AllRealParts, desc)
				State.PersistentHiddenDirty = true
			end
			target.PendingRebuild = true
		elseif desc:IsA("Highlight") then
			if CONFIG.HideRealCharacterHighlights and target.RealHiddenActive then
				if target.SavedRealHighlights[desc] == nil then
					target.SavedRealHighlights[desc] = desc.Enabled
				end
				desc.Enabled = false
			end
		elseif
			desc:IsA("Accessory")
			or desc:IsA("Tool")
			or desc:IsA("Shirt")
			or desc:IsA("Pants")
			or desc:IsA("BodyColors")
			or desc:IsA("ShirtGraphic")
			or desc:IsA("Humanoid")
		then
			target.PendingRebuild = true
		end
	end)

	target.DescRemovingConn = model.DescendantRemoving:Connect(function(desc: Instance)
		if desc:IsA("BasePart") then
			restoreSingleRealPart(target, desc)
			State.PersistentHiddenDirty = true
			target.PendingRebuild = true
		elseif desc:IsA("Highlight") then
			local wasEnabled = target.SavedRealHighlights[desc]
			if wasEnabled ~= nil then
				if desc.Parent ~= nil then
					desc.Enabled = wasEnabled
				end
				target.SavedRealHighlights[desc] = nil
			end
		elseif
			desc:IsA("Accessory")
			or desc:IsA("Tool")
			or desc:IsA("Shirt")
			or desc:IsA("Pants")
			or desc:IsA("BodyColors")
			or desc:IsA("ShirtGraphic")
			or desc:IsA("Humanoid")
		then
			target.PendingRebuild = true
		end
	end)

	target.AncestryConn = model.AncestryChanged:Connect(function()
		State.PendingTargetScan = true
	end)

	return target
end

local function destroyTargetRecord(target: TargetRecord)
	if target.DescAddedConn then
		target.DescAddedConn:Disconnect()
		target.DescAddedConn = nil
	end
	if target.DescRemovingConn then
		target.DescRemovingConn:Disconnect()
		target.DescRemovingConn = nil
	end
	if target.AncestryConn then
		target.AncestryConn:Disconnect()
		target.AncestryConn = nil
	end

	restoreAllRealVisualsForTarget(target)
	clearTargetPartRecords(target)

	if target.MaskModel then
		target.MaskModel:Destroy()
	end
	if target.ExtraMaskFolder then
		target.ExtraMaskFolder:Destroy()
	end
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
	local candidateModels: { Model } = {}

	-- 1) workspace.Alices: เจอใครในโฟลเดอร์นี้ (รวมถึงตัวเราหรือใคร) ไฮไลท์ทั้งหมด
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

	-- 2) workspace.Teachers และ workspace.Students: เฉพาะคนที่เป็น Teams.Teachers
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

	local changed = false

	-- ลบคนที่ออกจากโฟลเดอร์ / ออกจากเกม / ย้ายทีม และคืนค่าตัวละครจริงทันที
	local toRemove: { Model } = {}
	for model, target in pairs(State.TargetsByModel) do
		if not desired[model] or not model:IsDescendantOf(workspace) then
			table.insert(toRemove, model)
			destroyTargetRecord(target)
			changed = true
		end
	end
	for i = 1, #toRemove do
		State.TargetsByModel[toRemove[i]] = nil
	end

	-- เพิ่มเป้าหมายใหม่
	for model in pairs(desired) do
		if State.TargetsByModel[model] == nil then
			local created = createTargetRecord(model)
			if created then
				State.TargetsByModel[model] = created
				changed = true
			end
		end
	end

	if changed or #State.TargetList == 0 then
		table.clear(State.TargetList)
		for _, target in pairs(State.TargetsByModel) do
			table.insert(State.TargetList, target)
		end
		State.PersistentHiddenDirty = true
	end

	-- ถ้าไม่มีใครอยู่เลย -> คืนค่าทุกอย่างและปิดไฮไลท์ทันที
	if #State.TargetList == 0 then
		restoreLocalHiddenTransparency()
		table.clear(State.PersistentHiddenParts)
		setGuiVisible(false)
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

local function isPointOccludedForTarget(target: TargetRecord, camPos: Vector3, partPos: Vector3): boolean
	if not CONFIG.EnableWallOcclusion then
		return false
	end

	local offset = partPos - camPos
	if offset.Magnitude <= CONFIG.OcclusionSkipDistanceStuds then
		return false
	end

	local rayParams = target.OcclusionRayParams
	if not rayParams then
		return false
	end

	local result = workspace:Raycast(camPos, offset, rayParams)
	if not result then
		return false
	end

	local hit = result.Instance
	if not (hit:IsA("BasePart") and hit.Transparency >= CONFIG.WallOcclusionTransparencyThreshold) then
		return true
	end

	local tempIgnore: { Instance } = table.clone(target.OcclusionBaseIgnore)
	table.insert(tempIgnore, hit)
	rayParams.FilterDescendantsInstances = tempIgnore

	local occluded = false
	for _ = 2, CONFIG.MaxOcclusionRaySteps do
		local nextResult = workspace:Raycast(camPos, offset, rayParams)
		if not nextResult then
			occluded = false
			break
		end
		local nextHit = nextResult.Instance
		if nextHit:IsA("BasePart") and nextHit.Transparency >= CONFIG.WallOcclusionTransparencyThreshold then
			table.insert(tempIgnore, nextHit)
			rayParams.FilterDescendantsInstances = tempIgnore
		else
			occluded = true
			break
		end
	end

	rayParams.FilterDescendantsInstances = target.OcclusionBaseIgnore
	return occluded
end

local function hideRecord(rec: VisualPartRecord, dt: number)
	if rec.WasVisible then
		rec.WasVisible = false
		rec.HiddenDuration = 0
		if rec.LastMaskTransparency ~= 1 then
			rec.LastMaskTransparency = 1
			rec.MaskClone.Transparency = 1
		end
		if not rec.OutlinesParked then
			local outlines = rec.OutlineClones
			for i = 1, #outlines do
				outlines[i].Transparency = 1
			end
		end
	else
		rec.HiddenDuration += dt
	end

	if rec.HiddenDuration >= CONFIG.ParkDelaySeconds then
		if not rec.OutlinesParked then
			rec.OutlinesParked = true
			local outlines = rec.OutlineClones
			for i = 1, #outlines do
				outlines[i].Parent = nil
			end
		end
		if rec.CanParkMask and not rec.MaskParked then
			rec.MaskParked = true
			rec.MaskClone.Parent = nil
		end
	end
end

local function hideTarget(target: TargetRecord, dt: number)
	local records = target.PartRecords
	for i = 1, #records do
		hideRecord(records[i], dt)
	end
end

local function hideLocalCharacterAllRealParts(target: TargetRecord)
	if not CONFIG.HideRealCharacter then
		return
	end

	local localParts = State.LocalHiddenParts
	local localMods = State.LocalHiddenMods
	local realParts = target.AllRealParts

	for i = 1, #realParts do
		local part = realParts[i]
		if part.Parent ~= nil then
			local saved = target.SavedRealParts[part]
			if not saved then
				target.SavedRealParts[part] = {
					CastShadow = part.CastShadow,
					LocalMod = part.LocalTransparencyModifier,
				}
			end

			if CONFIG.HideRealCharacterShadows and part.CastShadow then
				part.CastShadow = false
			end

			local nextIdx = State.LocalHiddenCount + 1
			State.LocalHiddenCount = nextIdx
			localParts[nextIdx] = part
			localMods[nextIdx] = part.LocalTransparencyModifier
			part.LocalTransparencyModifier = 1
		end
	end
end

local function updateTarget(
	target: TargetRecord,
	outlineFolder: Folder,
	localChar: Model?,
	shouldSamplePose: boolean,
	ringBasisChanged: boolean,
	camCF: CFrame,
	camPos: Vector3,
	focalLength: number,
	tanHalfFov: number,
	aspect: number,
	dt: number
): boolean
	local model = target.Model
	if model.Parent == nil or not model:IsDescendantOf(workspace) then
		State.PendingTargetScan = true
		hideTarget(target, dt)
		return false
	end

	if target.PendingRebuild then
		target.PendingRebuild = false
		rebuildTargetVisuals(target)
		shouldSamplePose = true
	end

	local isLocalTarget = (localChar ~= nil and model == localChar)

	if CONFIG.IgnoreDeadCharacters and target.Humanoid and target.Humanoid.Health <= 0 then
		if target.RealHiddenActive then
			restoreAllRealVisualsForTarget(target)
		end
		hideTarget(target, dt)
		return false
	end

	-- ตรวจให้แน่ใจว่าตัวละครจริงถูกซ่อนอยู่เสมอ
	if CONFIG.HideRealCharacter and not target.RealHiddenActive then
		applyRealHideForTarget(target, isLocalTarget)
	end

	local rootPart = target.RootPart
	if not rootPart or rootPart.Parent == nil then
		rootPart = findCharacterRoot(model)
		target.RootPart = rootPart
	end
	local rootCF: CFrame? = if rootPart then rootPart.CFrame else nil

	-- Frustum culling ระดับตัวละคร (ตัวจริงยังคงถูกซ่อนอยู่แม้จะอยู่นอกจอ)
	if rootCF then
		local rootCamPos = camCF:PointToObjectSpace(rootCF.Position)
		local rootZ = -rootCamPos.Z
		local pad = CONFIG.CharacterFrustumPaddingStuds
		if rootZ + pad <= CONFIG.NearClipZ then
			hideTarget(target, dt)
			if isLocalTarget then
				hideLocalCharacterAllRealParts(target)
			end
			return false
		end
		if rootZ > pad then
			local halfH = rootZ * tanHalfFov
			if math.abs(rootCamPos.Y) > halfH + pad or math.abs(rootCamPos.X) > halfH * aspect + pad then
				hideTarget(target, dt)
				if isLocalTarget then
					hideLocalCharacterAllRealParts(target)
				end
				return false
			end
		end
	end

	local records = target.PartRecords
	local bodyDirs = State.WorldRingDirsBody
	local extraDirs = State.WorldRingDirsExtra

	local usePoseOnly = isLocalTarget and CONFIG.LocalTargetPoseOnly and rootCF ~= nil
	local nearZ = CONFIG.NearClipZ
	local refStuds = CONFIG.ReferenceThicknessStuds
	local minPx = CONFIG.MinOutlineThicknessPx
	local maxPx = CONFIG.MaxOutlineThicknessPx
	local invFocal = 1 / focalLength
	local checkWallOcclusion = CONFIG.EnableWallOcclusion

	local anyVisible = false

	for i = 1, #records do
		local rec = records[i]
		local orig = rec.Original
		if orig.Parent == nil then
			target.PendingRebuild = true
			hideRecord(rec, dt)
		else
			-- สำหรับตัวละครอื่น เราซ่อนด้วย LocalTransparencyModifier=1 ตลอดเวลา จึงอ่านความโปร่งใสจาก orig.Transparency ตรงๆ
			local baseT = orig.Transparency
			local effT = if isLocalTarget
				then (baseT + orig.LocalTransparencyModifier * (1 - baseT))
				else baseT
			local maxT = if rec.IsTool then CONFIG.ToolTransparencyThreshold else CONFIG.PartTransparencyThreshold

			if effT >= maxT then
				hideRecord(rec, dt)
			else
				if shouldSamplePose or not rec.HasSampledPose then
					local origCF = orig.CFrame
					rec.SampledWorldCF = origCF
					if usePoseOnly and rootCF then
						rec.SampledLocalCF = rootCF:ToObjectSpace(origCF)
					end
					rec.SampledSize = orig.Size
					rec.HasSampledPose = true
				end

				local renderCF = if usePoseOnly and rootCF
					then (rootCF * rec.SampledLocalCF)
					else rec.SampledWorldCF
				local renderSize = rec.SampledSize

				local camSpacePos = camCF:PointToObjectSpace(renderCF.Position)
				local zDepth = -camSpacePos.Z
				local boundRadius = renderSize.Magnitude * 0.6 + 0.55

				local inFrustum = (zDepth + boundRadius > nearZ)
				if inFrustum and zDepth > boundRadius then
					local halfH = zDepth * tanHalfFov
					if math.abs(camSpacePos.Y) > halfH + boundRadius or math.abs(camSpacePos.X) > halfH * aspect + boundRadius then
						inFrustum = false
					end
				end

				if not inFrustum then
					hideRecord(rec, dt)
				else
					local occluded = false
					if checkWallOcclusion then
						if shouldSamplePose or not rec.WasVisible then
							rec.CachedOccluded = isPointOccludedForTarget(target, camPos, renderCF.Position)
						end
						occluded = rec.CachedOccluded
					end

					if occluded then
						hideRecord(rec, dt)
					else
						anyVisible = true
						local justBecameVisible = not rec.WasVisible
						rec.WasVisible = true
						rec.HiddenDuration = 0

						local maskClone = rec.MaskClone
						if rec.MaskParked then
							rec.MaskParked = false
							maskClone.Parent = rec.MaskParent
						end

						local cfChanged = justBecameVisible or (renderCF ~= rec.LastRenderCF)
						if cfChanged then
							rec.LastRenderCF = renderCF
							maskClone.CFrame = renderCF
						end

						local sizeChanged = renderSize ~= rec.LastSize
						if sizeChanged then
							rec.LastSize = renderSize
							maskClone.Size = renderSize
						end

						local origColor = orig.Color
						if origColor ~= rec.LastMaskColor then
							rec.LastMaskColor = origColor
							maskClone.Color = origColor
						end

						if effT ~= rec.LastMaskTransparency then
							rec.LastMaskTransparency = effT
							maskClone.Transparency = effT
						end

						local outlineClones = rec.OutlineClones
						local outlineCount = #outlineClones
						if outlineCount > 0 then
							local clampedDepth = if zDepth > 0.35 then zDepth else 0.35
							local targetPx = math.clamp((refStuds / clampedDepth) * focalLength, minPx, maxPx)
							local worldRadius = targetPx * clampedDepth * invFocal

							local unparkedNow = rec.OutlinesParked
							local radiusTol = math.max(0.002, worldRadius * 0.04)
							local radiusChanged = math.abs(worldRadius - rec.LastOutlineRadius) > radiusTol
							local needsOutlineTransform = cfChanged or ringBasisChanged or radiusChanged or unparkedNow

							if needsOutlineTransform or sizeChanged or justBecameVisible then
								rec.LastOutlineRadius = worldRadius
								local ringDirs = if rec.UseBodyRing then bodyDirs else extraDirs

								if unparkedNow then
									rec.OutlinesParked = false
								end

								for dirIdx = 1, outlineCount do
									local oc = outlineClones[dirIdx]
									if needsOutlineTransform then
										oc.CFrame = renderCF + ringDirs[dirIdx] * worldRadius
									end
									if sizeChanged then
										oc.Size = renderSize
									end
									if justBecameVisible or unparkedNow then
										oc.Transparency = 0
									end
									if unparkedNow then
										oc.Parent = outlineFolder
									end
								end
							end
						end
					end
				end
			end
		end
	end

	-- ซ่อนตัวละครจริงของเราเองทุกชิ้นหลังจากอ่านค่า First-Person เสร็จแล้ว
	if isLocalTarget then
		hideLocalCharacterAllRealParts(target)
	end

	return anyVisible
end

local function onRenderStep(deltaTime: number)
	if not State.IsRunning then
		return
	end

	local clampedDt = if deltaTime > 0.25 then 0.25 else deltaTime
	State.LightAuditAccumulator += clampedDt
	State.TargetAuditAccumulator += clampedDt

	if State.PendingFolderRebind then
		State.PendingFolderRebind = false
		bindTrackedFolders()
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

	-- ถ้าไม่มี Alice และไม่มีใครอยู่ทีมครู -> พักทันที ไม่กิน FPS
	local targetList = State.TargetList
	local targetCount = #targetList
	if targetCount == 0 then
		setGuiVisible(false)
		return
	end

	local camera = workspace.CurrentCamera
	if not camera then
		restoreLocalHiddenTransparency()
		setGuiVisible(false)
		return
	end

	ensureGui()
	local outlineFolder = State.OutlineFolder
	if not outlineFolder then
		return
	end

	if State.LightAuditAccumulator >= CONFIG.LightAuditIntervalSeconds then
		State.LightAuditAccumulator = 0
		syncMaskAmbientAndColor()
	end

	local swipePhase = syncPhaseFromOtherScripts(clampedDt)
	State.GradientAccumulator += clampedDt

	-- ล็อกจังหวะ 20 FPS สำหรับทุกตัวละครเป้าหมาย
	local steppedEnabled = CONFIG.TargetBodyFPS > 0
	local shouldSamplePose = true
	if steppedEnabled then
		local stepInterval = 1 / CONFIG.TargetBodyFPS
		State.PoseAccumulator += clampedDt
		if State.PoseAccumulator >= stepInterval then
			State.PoseAccumulator %= stepInterval
			shouldSamplePose = true
		else
			shouldSamplePose = false
		end
	else
		State.PoseAccumulator = 0
	end

	local vpCam = State.ViewportCamera
	if vpCam and CONFIG.ViewportRenderFPS > 0 then
		State.ViewportCamAccumulator += clampedDt
		local vpInterval = 1 / CONFIG.ViewportRenderFPS
		if State.ViewportCamAccumulator >= vpInterval then
			State.ViewportCamAccumulator %= vpInterval
			vpCam.CFrame = camera.CFrame
			vpCam.FieldOfView = camera.FieldOfView
		end
	else
		if State.OutlineViewport and State.OutlineViewport.CurrentCamera ~= camera then
			State.OutlineViewport.CurrentCamera = camera
		end
		if State.MaskViewport and State.MaskViewport.CurrentCamera ~= camera then
			State.MaskViewport.CurrentCamera = camera
		end
	end

	local viewportSize = camera.ViewportSize
	if viewportSize.X <= 0 or viewportSize.Y <= 0 then
		return
	end

	local fov = camera.FieldOfView
	if fov ~= State.LastFov or viewportSize.X ~= State.LastViewportX or viewportSize.Y ~= State.LastViewportY then
		State.LastFov = fov
		State.LastViewportX = viewportSize.X
		State.LastViewportY = viewportSize.Y
		local tanHalf = math.tan(math.rad(fov * 0.5))
		State.CachedTanHalfFov = tanHalf
		State.CachedAspect = viewportSize.X / viewportSize.Y
		State.CachedFocalLength = (viewportSize.Y * 0.5) / tanHalf
	end

	local camCF = if vpCam then vpCam.CFrame else camera.CFrame
	syncMaskLightDirection(camCF)

	local camRight = camCF.RightVector
	local camUp = camCF.UpVector
	local ringBasisChanged = State.LastOutlineRight:Dot(camRight) < 0.999 or State.LastOutlineUp:Dot(camUp) < 0.999
	if ringBasisChanged then
		State.LastOutlineRight = camRight
		State.LastOutlineUp = camUp
		local bodyWorld = State.WorldRingDirsBody
		for idx = 1, #BODY_RING_DIRS do
			local d = BODY_RING_DIRS[idx]
			bodyWorld[idx] = camRight * d.X + camUp * d.Y
		end
		local extraWorld = State.WorldRingDirsExtra
		for idx = 1, #EXTRA_RING_DIRS do
			local d = EXTRA_RING_DIRS[idx]
			extraWorld[idx] = camRight * d.X + camUp * d.Y
		end
	end

	local localChar = localPlayer.Character
	local camPos = camCF.Position
	local focalLength = State.CachedFocalLength
	local tanHalfFov = State.CachedTanHalfFov
	local aspect = State.CachedAspect

	local anyVisible = false
	for i = 1, targetCount do
		if
			updateTarget(
				targetList[i],
				outlineFolder,
				localChar,
				shouldSamplePose,
				ringBasisChanged,
				camCF,
				camPos,
				focalLength,
				tanHalfFov,
				aspect,
				clampedDt
			)
		then
			anyVisible = true
		end
	end

	if anyVisible then
		local gradientInterval = 1 / math.max(CONFIG.GradientUpdateFPS, 1)
		if State.GradientAccumulator >= gradientInterval then
			State.GradientAccumulator %= gradientInterval
			updateOutlineGradient(swipePhase)
		end
	end

	setGuiVisible(anyVisible)
	enforceHiddenRealParts()
end

local function cleanupAll()
	State.IsRunning = false

	pcall(function()
		RunService:UnbindFromRenderStep(RENDER_STEP_NAME)
	end)
	pcall(function()
		RunService:UnbindFromRenderStep(RESTORE_STEP_NAME)
	end)

	if State.EnforceSteppedConn then
		State.EnforceSteppedConn:Disconnect()
		State.EnforceSteppedConn = nil
	end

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

	restoreLocalHiddenTransparency()

	for _, target in pairs(State.TargetsByModel) do
		destroyTargetRecord(target)
	end
	table.clear(State.TargetsByModel)
	table.clear(State.TargetList)
	table.clear(State.PersistentHiddenParts)

	if State.ScreenGui then
		pcall(function()
			State.ScreenGui:Destroy()
		end)
		State.ScreenGui = nil
		State.OutlineGroup = nil
		State.OutlineGradient = nil
		State.OutlineViewport = nil
		State.MaskViewport = nil
		State.OutlineFolder = nil
		State.MasksRootFolder = nil
		State.ViewportCamera = nil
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

	ensureGui()
	syncMaskAmbientAndColor()
	updateOutlineGradient(State.SwipePhase)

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

	-- รันก่อน Camera เพื่อคืนค่าตัวเราเอง และรันที่ Last - 1 เพื่อคุมก่อน HandVisual ไม่ให้ซ้อน 2 รอบ
	RunService:BindToRenderStep(RESTORE_STEP_NAME, Enum.RenderPriority.Camera.Value - 2, restoreLocalHiddenTransparency)
	RunService:BindToRenderStep(RENDER_STEP_NAME, Enum.RenderPriority.Last.Value - 1, onRenderStep)
	State.EnforceSteppedConn = RunService.RenderStepped:Connect(enforceHiddenRealParts)

	if currentScript then
		State.DestroyingConn = currentScript.Destroying:Connect(cleanupAll)
	end
end

startSystem()