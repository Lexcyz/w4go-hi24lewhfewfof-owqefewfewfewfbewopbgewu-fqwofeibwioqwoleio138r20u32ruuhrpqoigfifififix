--!strict

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui") :: PlayerGui
local currentScript: Instance? = script

local RENDER_STEP_NAME = "LockerMeshGradientRender"
local GLOBAL_CLEANUP_KEY = "__LockerMeshGradientCleanup__"
local SYSTEM_ATTRIBUTE_KEY = "LockerMeshGradientSystem"
local SCRIPT_MARKER_NAME = "LockerMeshGradientScript"
local SURFACE_GUI_PREFIX = "LockerMeshGradientFace_"
local OUTLINE_SYNC_GUI_NAME = "LockerRainbowOutlineGui"
local OUTLINE_HORIZONTAL_CYCLES = 0.85
local OUTLINE_VERTICAL_CYCLES = 0.65

local ALL_NORMAL_FACES: { Enum.NormalId } = {
	Enum.NormalId.Front,
	Enum.NormalId.Back,
	Enum.NormalId.Left,
	Enum.NormalId.Right,
	Enum.NormalId.Top,
	Enum.NormalId.Bottom,
}

local BOX_EDGE_INDICES: { { number } } = {
	{ 1, 2 },
	{ 2, 3 },
	{ 3, 4 },
	{ 4, 1 },
	{ 5, 6 },
	{ 6, 7 },
	{ 7, 8 },
	{ 8, 5 },
	{ 1, 5 },
	{ 2, 6 },
	{ 3, 7 },
	{ 4, 8 },
}

local CORNER_SIGNS: { Vector3 } = {
	Vector3.new(-1, -1, -1),
	Vector3.new(1, -1, -1),
	Vector3.new(1, 1, -1),
	Vector3.new(-1, 1, -1),
	Vector3.new(-1, -1, 1),
	Vector3.new(1, -1, 1),
	Vector3.new(1, 1, 1),
	Vector3.new(-1, 1, 1),
}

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
	GradientSwipeSpeed = 0.45,
	GradientCycles = 0.85,
	HorizontalRainbowCycles = 0.85,
	VerticalRainbowCycles = 0.65,
	GradientRotation = 90,
	GradientKeypointCount = 12,
	GradientTransparency = 0,
	SurfaceBrightness = 1.2,
	SurfaceLightInfluence = 0,
	SurfaceZOffset = 0.01,
	SurfaceCanvasSize = 256,
	AlwaysOnTop = false,
	OverrideBaseMaterial = true,
	BaseMaterial = Enum.Material.SmoothPlastic,
	HideSurfaceAppearance = true,
	HideOriginalTextures = true,
	PartTransparencyThreshold = 0.99,
	AuditIntervalSeconds = 0.5,
	NearClipZ = 0.25,
	MinVisualExtentPx = 10,
	SyncWithOutlineGui = true,
	PhaseSyncMaxError = 0.03,
	IncludeJollyTarget = true,
	JollyFolderName = "JOLLY stuff (delete after christmas)",
	JollyChildIndex = 251,
	RequireLockerChecksForJolly = false,
}

type TargetKind = "Locker" | "Jolly"

type SpecialMeshBackup = {
	Mesh: SpecialMesh,
	OriginalTextureId: string,
}

type AppearanceBackup = {
	Appearance: SurfaceAppearance,
	OriginalParent: Instance,
}

type TextureBackup = {
	DecalInstance: Decal,
	OriginalTransparency: number,
}

type FaceOverlayItem = {
	SurfaceGui: SurfaceGui,
	Frame: Frame,
	Gradient: UIGradient,
	Face: Enum.NormalId,
}

type PartGradientRecord = {
	Part: BasePart,
	OriginalColor: Color3,
	OriginalMaterial: Enum.Material,
	OriginalUsePartColor: boolean?,
	SpecialMeshBackups: { SpecialMeshBackup },
	AppearanceBackups: { AppearanceBackup },
	TextureBackups: { TextureBackup },
	FaceOverlays: { FaceOverlayItem },
	MinYRatio: number,
	MaxYRatio: number,
}

type MeshGradientEntry = {
	Target: Instance,
	TargetKind: TargetKind,
	AnchorPart: BasePart,
	LocalCorners: { Vector3 },
	WorldCorners: { Vector3 },
	LastAnchorCFrame: CFrame,
	PartRecords: { PartGradientRecord },
}

type ScreenBounds = {
	MinX: number,
	SpanX: number,
	MinY: number,
	SpanY: number,
}

type LockerWatchRecord = {
	Locker: Instance,
	ChildAddedConn: RBXScriptConnection,
	ChildRemovedConn: RBXScriptConnection,
	DescendantAddedConn: RBXScriptConnection,
	DescendantRemovingConn: RBXScriptConnection,
	AncestryChangedConn: RBXScriptConnection,
	WatchedPrompt: ProximityPrompt?,
	PromptEnabledConn: RBXScriptConnection?,
	PromptAncestryConn: RBXScriptConnection?,
}

type JollyWatchRecord = {
	Target: Instance,
	ChildAddedConn: RBXScriptConnection,
	ChildRemovedConn: RBXScriptConnection,
	DescendantAddedConn: RBXScriptConnection,
	DescendantRemovingConn: RBXScriptConnection,
	AncestryChangedConn: RBXScriptConnection,
	WatchedPrompt: ProximityPrompt?,
	PromptEnabledConn: RBXScriptConnection?,
	PromptAncestryConn: RBXScriptConnection?,
}

local State = {
	CurrentLockersFolder = nil :: Instance?,
	LockersFolderChildAddedConn = nil :: RBXScriptConnection?,
	LockersFolderChildRemovedConn = nil :: RBXScriptConnection?,
	CurrentJollyFolder = nil :: Instance?,
	JollyFolderChildAddedConn = nil :: RBXScriptConnection?,
	JollyFolderChildRemovedConn = nil :: RBXScriptConnection?,
	DestroyingConn = nil :: RBXScriptConnection?,
	TrackedLockers = {} :: { [Instance]: LockerWatchRecord },
	TrackedJolly = {} :: { [Instance]: JollyWatchRecord },
	ActiveEntries = {} :: { [Instance]: MeshGradientEntry },
	SwipePhase = 0,
	AuditAccumulator = 0,
	IsRunning = false,
}

local function ensurePlayerGui(): PlayerGui
	local activePlayerGui = localPlayer:FindFirstChildOfClass("PlayerGui")
	if activePlayerGui then
		playerGui = activePlayerGui
	elseif not playerGui or not playerGui.Parent then
		playerGui = localPlayer:WaitForChild("PlayerGui") :: PlayerGui
	end
	return playerGui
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

	pcall(function()
		RunService:UnbindFromRenderStep(RENDER_STEP_NAME)
	end)

	local activeGui = ensurePlayerGui()
	local playerGuiChildren = activeGui:GetChildren()
	for index = 1, #playerGuiChildren do
		local guiChild = playerGuiChildren[index]
		if
			guiChild:GetAttribute(SYSTEM_ATTRIBUTE_KEY) == true
			or string.sub(guiChild.Name, 1, #SURFACE_GUI_PREFIX) == SURFACE_GUI_PREFIX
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
					guiChild:GetAttribute(SYSTEM_ATTRIBUTE_KEY) == true
					or string.sub(guiChild.Name, 1, #SURFACE_GUI_PREFIX) == SURFACE_GUI_PREFIX
				then
					guiChild:Destroy()
				end
			end
		end)
	end

	local targetScriptName: string? = nil
	if currentScript then
		targetScriptName = currentScript.Name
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
						sibling.Name == targetScriptName
						or sibling.Name == SCRIPT_MARKER_NAME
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

	local workspaceDescendants = workspace:GetDescendants()
	for index = 1, #workspaceDescendants do
		local descendant = workspaceDescendants[index]
		if descendant ~= currentScript and descendant.Parent ~= nil then
			if descendant:IsA("LuaSourceContainer") then
				local shouldDeleteScript = descendant.Name == SCRIPT_MARKER_NAME
					or descendant:GetAttribute(SYSTEM_ATTRIBUTE_KEY) == true
					or (targetScriptName ~= nil and descendant.Name == targetScriptName)
				if shouldDeleteScript then
					pcall(function()
						descendant:Destroy()
					end)
				end
			elseif
				descendant:GetAttribute(SYSTEM_ATTRIBUTE_KEY) == true
				or string.sub(descendant.Name, 1, #SURFACE_GUI_PREFIX) == SURFACE_GUI_PREFIX
			then
				pcall(function()
					descendant:Destroy()
				end)
			end
		end
	end
end

local function resolveLockersFolder(): Instance?
	local areaFolder = workspace:FindFirstChild("Area")
	if not areaFolder then
		return nil
	end

	local mapFolder = areaFolder:FindFirstChild("Map")
	if not mapFolder then
		return nil
	end

	local specialFolder = mapFolder:FindFirstChild("Special")
	if not specialFolder then
		return nil
	end

	local lockersFolder = specialFolder:FindFirstChild("Lockers")
	if not lockersFolder then
		return nil
	end

	return lockersFolder
end

local function resolveJollyFolder(): Instance?
	if not CONFIG.IncludeJollyTarget then
		return nil
	end

	local areaFolder = workspace:FindFirstChild("Area")
	if not areaFolder then
		return nil
	end

	local jollyFolder = areaFolder:FindFirstChild(CONFIG.JollyFolderName)
	if not jollyFolder then
		return nil
	end

	return jollyFolder
end

local function resolveJollyTarget(jollyFolder: Instance?): Instance?
	if not jollyFolder or not jollyFolder:IsDescendantOf(workspace) then
		return nil
	end

	local children = jollyFolder:GetChildren()
	local target = children[CONFIG.JollyChildIndex]
	if not target or not target:IsDescendantOf(workspace) then
		return nil
	end

	return target
end

local function hasLockerIndicator(locker: Instance): boolean
	local indicator = locker:FindFirstChild("Indicator")
	if not indicator then
		return false
	end

	if indicator.Parent ~= locker then
		return false
	end

	return true
end

local function findClickableProximityPrompt(target: Instance): (boolean, ProximityPrompt?)
	local targetChildren = target:GetChildren()
	local fallbackPrompt: ProximityPrompt? = nil

	for index = 1, #targetChildren do
		local child = targetChildren[index]
		if child.Name == "ProximityPrompt" then
			if child:IsA("ProximityPrompt") then
				if child.Enabled then
					return true, child
				end
				fallbackPrompt = child
			else
				local nestedPrompt = child:FindFirstChildWhichIsA("ProximityPrompt", true)
				if nestedPrompt then
					if nestedPrompt.Enabled then
						return true, nestedPrompt
					end
					fallbackPrompt = nestedPrompt
				end
			end
		end
	end

	return false, fallbackPrompt
end

local function isValidLocker(locker: Instance?, lockersFolder: Instance?): boolean
	if not locker or not lockersFolder then
		return false
	end

	if not lockersFolder:IsDescendantOf(workspace) then
		return false
	end

	if locker.Parent ~= lockersFolder or not locker:IsDescendantOf(workspace) then
		return false
	end

	if not hasLockerIndicator(locker) then
		return false
	end

	local isPromptClickable = findClickableProximityPrompt(locker)
	if not isPromptClickable then
		return false
	end

	return true
end

local function isValidJollyTarget(target: Instance?, jollyFolder: Instance?): boolean
	if not CONFIG.IncludeJollyTarget then
		return false
	end

	if not target or not jollyFolder then
		return false
	end

	if not jollyFolder:IsDescendantOf(workspace) then
		return false
	end

	local resolvedTarget = resolveJollyTarget(jollyFolder)
	if resolvedTarget ~= target then
		return false
	end

	if CONFIG.RequireLockerChecksForJolly then
		if not hasLockerIndicator(target) then
			return false
		end
		local isPromptClickable = findClickableProximityPrompt(target)
		if not isPromptClickable then
			return false
		end
	end

	return true
end

local function isInsideIndicator(descendant: Instance, rootTarget: Instance): boolean
	local current: Instance? = descendant
	while current and current ~= rootTarget do
		if current.Name == "Indicator" then
			return true
		end
		current = current.Parent
	end
	return false
end

local function collectTargetParts(target: Instance, ignoreIndicator: boolean): { BasePart }
	local visibleParts: { BasePart } = {}
	local fallbackParts: { BasePart } = {}

	if target:IsA("BasePart") then
		if target.Transparency < CONFIG.PartTransparencyThreshold then
			table.insert(visibleParts, target)
		else
			table.insert(fallbackParts, target)
		end
	end

	local descendants = target:GetDescendants()
	for index = 1, #descendants do
		local item = descendants[index]
		if item:IsA("BasePart") then
			if (not ignoreIndicator) or (not isInsideIndicator(item, target)) then
				table.insert(fallbackParts, item)
				if item.Transparency < CONFIG.PartTransparencyThreshold then
					table.insert(visibleParts, item)
				end
			end
		end
	end

	if #visibleParts > 0 then
		return visibleParts
	end

	return fallbackParts
end

local function computeTargetOBB(target: Instance, ignoreIndicator: boolean): (BasePart?, { Vector3 }?, { Vector3 }?)
	if target:IsA("BasePart") then
		local half = target.Size * 0.5
		local localCorners: { Vector3 } = table.create(8)
		local worldCorners: { Vector3 } = table.create(8)
		local refCFrame = target.CFrame

		for index = 1, 8 do
			local sign = CORNER_SIGNS[index]
			local localPoint = Vector3.new(half.X * sign.X, half.Y * sign.Y, half.Z * sign.Z)
			localCorners[index] = localPoint
			worldCorners[index] = refCFrame:PointToWorldSpace(localPoint)
		end

		return target, localCorners, worldCorners
	end

	local descendants = target:GetDescendants()
	local visibleParts: { BasePart } = {}
	local fallbackParts: { BasePart } = {}
	local allParts: { BasePart } = {}

	for index = 1, #descendants do
		local item = descendants[index]
		if item:IsA("BasePart") then
			table.insert(allParts, item)
			if (not ignoreIndicator) or (not isInsideIndicator(item, target)) then
				table.insert(fallbackParts, item)
				if item.Transparency < CONFIG.PartTransparencyThreshold then
					table.insert(visibleParts, item)
				end
			end
		end
	end

	local selectedParts = visibleParts
	if #selectedParts == 0 then
		selectedParts = fallbackParts
	end
	if #selectedParts == 0 then
		selectedParts = allParts
	end
	if #selectedParts == 0 then
		return nil, nil, nil
	end

	local anchorPart: BasePart? = nil
	if target:IsA("Model") and target.PrimaryPart then
		for index = 1, #selectedParts do
			if selectedParts[index] == target.PrimaryPart then
				anchorPart = target.PrimaryPart
				break
			end
		end
	end

	if not anchorPart then
		local largestVolume = -1
		for index = 1, #selectedParts do
			local part = selectedParts[index]
			local size = part.Size
			local volume = size.X * size.Y * size.Z
			if volume > largestVolume then
				largestVolume = volume
				anchorPart = part
			end
		end
	end

	if not anchorPart then
		return nil, nil, nil
	end

	local refCFrame = anchorPart.CFrame
	local minX = math.huge
	local minY = math.huge
	local minZ = math.huge
	local maxX = -math.huge
	local maxY = -math.huge
	local maxZ = -math.huge

	for index = 1, #selectedParts do
		local part = selectedParts[index]
		local partCF = part.CFrame
		local half = part.Size * 0.5

		for cornerIndex = 1, 8 do
			local sign = CORNER_SIGNS[cornerIndex]
			local worldPoint = partCF:PointToWorldSpace(
				Vector3.new(half.X * sign.X, half.Y * sign.Y, half.Z * sign.Z)
			)
			local localPoint = refCFrame:PointToObjectSpace(worldPoint)

			if localPoint.X < minX then
				minX = localPoint.X
			end
			if localPoint.Y < minY then
				minY = localPoint.Y
			end
			if localPoint.Z < minZ then
				minZ = localPoint.Z
			end
			if localPoint.X > maxX then
				maxX = localPoint.X
			end
			if localPoint.Y > maxY then
				maxY = localPoint.Y
			end
			if localPoint.Z > maxZ then
				maxZ = localPoint.Z
			end
		end
	end

	local localCorners: { Vector3 } = {
		Vector3.new(minX, minY, minZ),
		Vector3.new(maxX, minY, minZ),
		Vector3.new(maxX, maxY, minZ),
		Vector3.new(minX, maxY, minZ),
		Vector3.new(minX, minY, maxZ),
		Vector3.new(maxX, minY, maxZ),
		Vector3.new(maxX, maxY, maxZ),
		Vector3.new(minX, maxY, maxZ),
	}

	local worldCorners: { Vector3 } = table.create(8)
	for index = 1, 8 do
		worldCorners[index] = refCFrame:PointToWorldSpace(localCorners[index])
	end

	return anchorPart, localCorners, worldCorners
end

local function refreshWorldCorners(entry: MeshGradientEntry): boolean
	local ignoreIndicator = entry.TargetKind == "Locker" or CONFIG.RequireLockerChecksForJolly
	if not entry.AnchorPart or not entry.AnchorPart:IsDescendantOf(workspace) then
		local newAnchor, newLocalCorners, newWorldCorners = computeTargetOBB(
			entry.Target,
			ignoreIndicator
		)
		if not newAnchor or not newLocalCorners or not newWorldCorners then
			return false
		end
		entry.AnchorPart = newAnchor
		entry.LocalCorners = newLocalCorners
		entry.WorldCorners = newWorldCorners
		entry.LastAnchorCFrame = newAnchor.CFrame
		return true
	end

	local currentCFrame = entry.AnchorPart.CFrame
	if currentCFrame ~= entry.LastAnchorCFrame then
		entry.LastAnchorCFrame = currentCFrame
		for index = 1, 8 do
			entry.WorldCorners[index] = currentCFrame:PointToWorldSpace(entry.LocalCorners[index])
		end
	end

	return true
end

local function circularDiff(a: number, b: number): number
	local diff = math.abs(a - b) % 1
	if diff > 0.5 then
		diff = 1 - diff
	end
	return diff
end

local function circularAverage(a: number, b: number): number
	local delta = (b - a) % 1
	if delta > 0.5 then
		delta -= 1
	elseif delta < -0.5 then
		delta += 1
	end
	local avg = (a + delta * 0.5) % 1
	if avg < 0 then
		avg += 1
	elseif avg >= 1 then
		avg -= 1
	end
	return avg
end

local function syncPhaseFromOutlineGui(viewportWidth: number, viewportHeight: number): number?
	if not CONFIG.SyncWithOutlineGui then
		return nil
	end

	local activeGui = ensurePlayerGui()
	local outlineGui = activeGui:FindFirstChild(OUTLINE_SYNC_GUI_NAME)
	if not outlineGui or not outlineGui:IsA("ScreenGui") then
		return nil
	end

	local fallbackPhase: number? = nil
	local fallbackError = math.huge
	local folders = outlineGui:GetChildren()

	for folderIndex = 1, #folders do
		local folder = folders[folderIndex]
		if folder:IsA("Folder") then
			local rawMinX = math.huge
			local rawMaxX = -math.huge
			local rawMinY = math.huge
			local rawMaxY = -math.huge
			local visibleEdgeCount = 0

			local bestLength = -1
			local bestStartX = 0
			local bestStartY = 0
			local bestEndX = 0
			local bestEndY = 0
			local bestGradient: UIGradient? = nil

			local folderChildren = folder:GetChildren()
			for childIndex = 1, #folderChildren do
				local child = folderChildren[childIndex]
				if child:IsA("Frame") and child.Visible then
					local gradient = child:FindFirstChildOfClass("UIGradient")
					if gradient then
						local midX = child.Position.X.Offset
						local midY = child.Position.Y.Offset
						local totalLen = child.Size.X.Offset
						local thickness = child.Size.Y.Offset
						local length = math.max(totalLen - thickness, 0)

						if length >= 0.5 then
							local halfLen = length * 0.5
							local halfTotal = totalLen * 0.5
							local rad = math.rad(child.Rotation)
							local ux = math.cos(rad)
							local uy = math.sin(rad)

							local cx1 = midX - ux * halfLen
							local cy1 = midY - uy * halfLen
							local cx2 = midX + ux * halfLen
							local cy2 = midY + uy * halfLen

							if cx1 < rawMinX then
								rawMinX = cx1
							end
							if cx1 > rawMaxX then
								rawMaxX = cx1
							end
							if cx2 < rawMinX then
								rawMinX = cx2
							end
							if cx2 > rawMaxX then
								rawMaxX = cx2
							end
							if cy1 < rawMinY then
								rawMinY = cy1
							end
							if cy1 > rawMaxY then
								rawMaxY = cy1
							end
							if cy2 < rawMinY then
								rawMinY = cy2
							end
							if cy2 > rawMaxY then
								rawMaxY = cy2
							end

							visibleEdgeCount += 1

							if length > bestLength then
								bestLength = length
								bestStartX = midX - ux * halfTotal
								bestStartY = midY - uy * halfTotal
								bestEndX = midX + ux * halfTotal
								bestEndY = midY + uy * halfTotal
								bestGradient = gradient
							end
						end
					end
				end
			end

			if visibleEdgeCount >= 3 and bestGradient ~= nil then
				local keypoints = bestGradient.Color.Keypoints
				local keypointCount = #keypoints
				if keypointCount >= 2 then
					local firstColor = keypoints[1].Value
					local lastColor = keypoints[keypointCount].Value
					local hStart, sStart, vStart = Color3.toHSV(firstColor)
					local hEnd, sEnd, vEnd = Color3.toHSV(lastColor)

					if sStart > 0.85 and vStart > 0.85 and sEnd > 0.85 and vEnd > 0.85 then
						local visibleMinX = math.clamp(rawMinX, 0, viewportWidth)
						local visibleMaxX = math.clamp(rawMaxX, 0, viewportWidth)
						local visibleMinY = math.clamp(rawMinY, 0, viewportHeight)
						local visibleMaxY = math.clamp(rawMaxY, 0, viewportHeight)
						local spanX = math.max(visibleMaxX - visibleMinX, 1)
						local spanY = math.max(visibleMaxY - visibleMinY, 1)

						local normStartX = (bestStartX - visibleMinX) / spanX
						local normStartY = (bestStartY - visibleMinY) / spanY
						local normEndX = (bestEndX - visibleMinX) / spanX
						local normEndY = (bestEndY - visibleMinY) / spanY

						local phaseStart = (
							normStartX * OUTLINE_HORIZONTAL_CYCLES
							+ normStartY * OUTLINE_VERTICAL_CYCLES
							- hStart
						) % 1
						if phaseStart < 0 then
							phaseStart += 1
						end

						local phaseEnd = (
							normEndX * OUTLINE_HORIZONTAL_CYCLES
							+ normEndY * OUTLINE_VERTICAL_CYCLES
							- hEnd
						) % 1
						if phaseEnd < 0 then
							phaseEnd += 1
						end

						local phaseError = circularDiff(phaseStart, phaseEnd)
						if phaseError <= CONFIG.PhaseSyncMaxError then
							local resolvedPhase = circularAverage(phaseStart, phaseEnd)
							local isFullyInsideViewport = rawMinX >= 1
								and rawMaxX <= viewportWidth - 1
								and rawMinY >= 1
								and rawMaxY <= viewportHeight - 1

							if isFullyInsideViewport then
								return resolvedPhase
							end

							if phaseError < fallbackError then
								fallbackError = phaseError
								fallbackPhase = resolvedPhase
							end
						end
					end
				end
			end
		end
	end

	return fallbackPhase
end

local function projectWorldPointToScreen(
	worldPoint: Vector3,
	camCF: CFrame,
	halfWidth: number,
	halfHeight: number,
	focalLength: number,
	nearZ: number
): (boolean, number, number)
	local camPoint = camCF:PointToObjectSpace(worldPoint)
	if camPoint.Z >= -nearZ then
		return false, 0, 0
	end

	local depth = -camPoint.Z
	local sx = halfWidth + (camPoint.X / depth) * focalLength
	local sy = halfHeight - (camPoint.Y / depth) * focalLength
	return true, sx, sy
end

local function computeEntryScreenBounds(
	entry: MeshGradientEntry,
	camCF: CFrame,
	halfWidth: number,
	halfHeight: number,
	focalLength: number,
	nearZ: number,
	viewportWidth: number,
	viewportHeight: number
): ScreenBounds?
	if not refreshWorldCorners(entry) then
		return nil
	end

	local camSpacePoints: { Vector3 } = table.create(8)
	local hasAnyFront = false
	local allInFront = true

	for index = 1, 8 do
		local camPoint = camCF:PointToObjectSpace(entry.WorldCorners[index])
		camSpacePoints[index] = camPoint
		if camPoint.Z < -nearZ then
			hasAnyFront = true
		else
			allInFront = false
		end
	end

	if not hasAnyFront then
		return nil
	end

	local hullMinX = math.huge
	local hullMaxX = -math.huge
	local hullMinY = math.huge
	local hullMaxY = -math.huge
	local hasProjectedPoint = false

	if allInFront then
		for index = 1, 8 do
			local camPoint = camSpacePoints[index]
			local depth = -camPoint.Z
			local sx = halfWidth + (camPoint.X / depth) * focalLength
			local sy = halfHeight - (camPoint.Y / depth) * focalLength
			hasProjectedPoint = true
			if sx < hullMinX then
				hullMinX = sx
			end
			if sx > hullMaxX then
				hullMaxX = sx
			end
			if sy < hullMinY then
				hullMinY = sy
			end
			if sy > hullMaxY then
				hullMaxY = sy
			end
		end
	else
		for index = 1, 12 do
			local edgePair = BOX_EDGE_INDICES[index]
			local pointA = camSpacePoints[edgePair[1]]
			local pointB = camSpacePoints[edgePair[2]]
			local aInFront = pointA.Z < -nearZ
			local bInFront = pointB.Z < -nearZ

			if aInFront and bInFront then
				local depthA = -pointA.Z
				local depthB = -pointB.Z
				local ax = halfWidth + (pointA.X / depthA) * focalLength
				local ay = halfHeight - (pointA.Y / depthA) * focalLength
				local bx = halfWidth + (pointB.X / depthB) * focalLength
				local by = halfHeight - (pointB.Y / depthB) * focalLength
				hasProjectedPoint = true

				if ax < hullMinX then
					hullMinX = ax
				end
				if ax > hullMaxX then
					hullMaxX = ax
				end
				if ay < hullMinY then
					hullMinY = ay
				end
				if ay > hullMaxY then
					hullMaxY = ay
				end
				if bx < hullMinX then
					hullMinX = bx
				end
				if bx > hullMaxX then
					hullMaxX = bx
				end
				if by < hullMinY then
					hullMinY = by
				end
				if by > hullMaxY then
					hullMaxY = by
				end
			elseif aInFront or bInFront then
				local alpha = (-nearZ - pointA.Z) / (pointB.Z - pointA.Z)
				local clippedPoint = pointA:Lerp(pointB, alpha)
				local frontPoint = if aInFront then pointA else pointB
				local depthFront = -frontPoint.Z
				local depthClip = -clippedPoint.Z
				local fx = halfWidth + (frontPoint.X / depthFront) * focalLength
				local fy = halfHeight - (frontPoint.Y / depthFront) * focalLength
				local cx = halfWidth + (clippedPoint.X / depthClip) * focalLength
				local cy = halfHeight - (clippedPoint.Y / depthClip) * focalLength
				hasProjectedPoint = true

				if fx < hullMinX then
					hullMinX = fx
				end
				if fx > hullMaxX then
					hullMaxX = fx
				end
				if fy < hullMinY then
					hullMinY = fy
				end
				if fy > hullMaxY then
					hullMaxY = fy
				end
				if cx < hullMinX then
					hullMinX = cx
				end
				if cx > hullMaxX then
					hullMaxX = cx
				end
				if cy < hullMinY then
					hullMinY = cy
				end
				if cy > hullMaxY then
					hullMaxY = cy
				end
			end
		end
	end

	if not hasProjectedPoint then
		return nil
	end

	local minExtent = CONFIG.MinVisualExtentPx
	if (hullMaxX - hullMinX) < minExtent and (hullMaxY - hullMinY) < minExtent then
		local centerX = (hullMinX + hullMaxX) * 0.5
		local centerY = (hullMinY + hullMaxY) * 0.5
		local halfExtentX = math.max((hullMaxX - hullMinX) * 0.5, minExtent * 0.5)
		local halfExtentY = math.max((hullMaxY - hullMinY) * 0.5, minExtent * 0.5)
		hullMinX = centerX - halfExtentX
		hullMaxX = centerX + halfExtentX
		hullMinY = centerY - halfExtentY
		hullMaxY = centerY + halfExtentY
	end

	local visibleMinX = math.clamp(hullMinX, 0, viewportWidth)
	local visibleMaxX = math.clamp(hullMaxX, 0, viewportWidth)
	local visibleMinY = math.clamp(hullMinY, 0, viewportHeight)
	local visibleMaxY = math.clamp(hullMaxY, 0, viewportHeight)

	return {
		MinX = visibleMinX,
		SpanX = math.max(visibleMaxX - visibleMinX, 1),
		MinY = visibleMinY,
		SpanY = math.max(visibleMaxY - visibleMinY, 1),
	}
end

local function getFaceWorldCorners(
	part: BasePart,
	faceNormal: Enum.NormalId
): (Vector3, Vector3, Vector3, Vector3)
	local cf = part.CFrame
	local half = part.Size * 0.5
	local hx = half.X
	local hy = half.Y
	local hz = half.Z

	if faceNormal == Enum.NormalId.Front then
		return
			cf:PointToWorldSpace(Vector3.new(hx, hy, -hz)),
			cf:PointToWorldSpace(Vector3.new(-hx, hy, -hz)),
			cf:PointToWorldSpace(Vector3.new(hx, -hy, -hz)),
			cf:PointToWorldSpace(Vector3.new(-hx, -hy, -hz))
	elseif faceNormal == Enum.NormalId.Back then
		return
			cf:PointToWorldSpace(Vector3.new(-hx, hy, hz)),
			cf:PointToWorldSpace(Vector3.new(hx, hy, hz)),
			cf:PointToWorldSpace(Vector3.new(-hx, -hy, hz)),
			cf:PointToWorldSpace(Vector3.new(hx, -hy, hz))
	elseif faceNormal == Enum.NormalId.Right then
		return
			cf:PointToWorldSpace(Vector3.new(hx, hy, hz)),
			cf:PointToWorldSpace(Vector3.new(hx, hy, -hz)),
			cf:PointToWorldSpace(Vector3.new(hx, -hy, hz)),
			cf:PointToWorldSpace(Vector3.new(hx, -hy, -hz))
	elseif faceNormal == Enum.NormalId.Left then
		return
			cf:PointToWorldSpace(Vector3.new(-hx, hy, -hz)),
			cf:PointToWorldSpace(Vector3.new(-hx, hy, hz)),
			cf:PointToWorldSpace(Vector3.new(-hx, -hy, -hz)),
			cf:PointToWorldSpace(Vector3.new(-hx, -hy, hz))
	elseif faceNormal == Enum.NormalId.Top then
		return
			cf:PointToWorldSpace(Vector3.new(-hx, hy, -hz)),
			cf:PointToWorldSpace(Vector3.new(hx, hy, -hz)),
			cf:PointToWorldSpace(Vector3.new(-hx, hy, hz)),
			cf:PointToWorldSpace(Vector3.new(hx, hy, hz))
	else
		return
			cf:PointToWorldSpace(Vector3.new(-hx, -hy, hz)),
			cf:PointToWorldSpace(Vector3.new(hx, -hy, hz)),
			cf:PointToWorldSpace(Vector3.new(-hx, -hy, -hz)),
			cf:PointToWorldSpace(Vector3.new(hx, -hy, -hz))
	end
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

local function buildRangeGradientSequence(
	startPhase: number,
	endPhase: number,
	swipePhase: number
): ColorSequence
	local count = CONFIG.GradientKeypointCount
	local keypoints: { ColorSequenceKeypoint } = table.create(count)
	local invDivisor = 1 / (count - 1)
	local deltaPhase = endPhase - startPhase

	for stepIndex = 1, count do
		local u = (stepIndex - 1) * invDivisor
		local samplePosition = startPhase + deltaPhase * u - swipePhase
		keypoints[stepIndex] = ColorSequenceKeypoint.new(u, sampleGradientColor(samplePosition))
	end

	return ColorSequence.new(keypoints)
end

local function buildFallbackPartGradientSequence(
	minRatio: number,
	maxRatio: number,
	swipePhase: number
): ColorSequence
	local topNormY = 1 - maxRatio
	local bottomNormY = 1 - minRatio
	local baseHorizontalOffset = 0.5 * CONFIG.HorizontalRainbowCycles
	local startPhase = baseHorizontalOffset + topNormY * CONFIG.VerticalRainbowCycles
	local endPhase = baseHorizontalOffset + bottomNormY * CONFIG.VerticalRainbowCycles
	return buildRangeGradientSequence(startPhase, endPhase, swipePhase)
end

local function createFaceOverlaysForPart(
	part: BasePart,
	targetKind: TargetKind,
	targetName: string
): { FaceOverlayItem }
	local activeGui = ensurePlayerGui()
	local overlays: { FaceOverlayItem } = table.create(#ALL_NORMAL_FACES)
	local canvasExtent = CONFIG.SurfaceCanvasSize

	for faceIndex = 1, #ALL_NORMAL_FACES do
		local faceNormal = ALL_NORMAL_FACES[faceIndex]

		local surfaceGui = Instance.new("SurfaceGui")
		surfaceGui.Name = SURFACE_GUI_PREFIX
			.. targetKind
			.. "_"
			.. targetName
			.. "_"
			.. part.Name
			.. "_"
			.. faceNormal.Name
		surfaceGui.Adornee = part
		surfaceGui.Face = faceNormal
		surfaceGui.ResetOnSpawn = false
		surfaceGui.AlwaysOnTop = CONFIG.AlwaysOnTop
		surfaceGui.LightInfluence = CONFIG.SurfaceLightInfluence
		surfaceGui.Brightness = CONFIG.SurfaceBrightness
		surfaceGui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
		surfaceGui.CanvasSize = Vector2.new(canvasExtent, canvasExtent)
		surfaceGui.ClipsDescendants = true
		surfaceGui.ZOffset = CONFIG.SurfaceZOffset
		surfaceGui.Enabled = true
		surfaceGui:SetAttribute(SYSTEM_ATTRIBUTE_KEY, true)

		local frame = Instance.new("Frame")
		frame.Name = "GradientFill"
		frame.Size = UDim2.fromScale(1, 1)
		frame.Position = UDim2.fromScale(0, 0)
		frame.BackgroundColor3 = Color3.new(1, 1, 1)
		frame.BackgroundTransparency = CONFIG.GradientTransparency
		frame.BorderSizePixel = 0
		frame.Parent = surfaceGui

		local gradient = Instance.new("UIGradient")
		gradient.Name = "MeshGradient"
		gradient.Rotation = CONFIG.GradientRotation
		gradient.Parent = frame

		surfaceGui.Parent = activeGui

		overlays[faceIndex] = {
			SurfaceGui = surfaceGui,
			Frame = frame,
			Gradient = gradient,
			Face = faceNormal,
		}
	end

	return overlays
end

local function backupAndPreparePart(
	part: BasePart,
	targetKind: TargetKind,
	targetName: string,
	minRatio: number,
	maxRatio: number
): PartGradientRecord
	local originalColor = part.Color
	local originalMaterial = part.Material
	local originalUsePartColor: boolean? = nil

	if part:IsA("PartOperation") then
		originalUsePartColor = part.UsePartColor
		pcall(function()
			part.UsePartColor = true
		end)
	end

	if CONFIG.OverrideBaseMaterial then
		pcall(function()
			part.Material = CONFIG.BaseMaterial
		end)
	end

	local specialMeshBackups: { SpecialMeshBackup } = {}
	local appearanceBackups: { AppearanceBackup } = {}
	local textureBackups: { TextureBackup } = {}

	local children = part:GetChildren()
	for index = 1, #children do
		local child = children[index]
		if CONFIG.HideOriginalTextures and child:IsA("SpecialMesh") then
			table.insert(specialMeshBackups, {
				Mesh = child,
				OriginalTextureId = child.TextureId,
			})
			pcall(function()
				child.TextureId = ""
			end)
		elseif CONFIG.HideSurfaceAppearance and child:IsA("SurfaceAppearance") then
			table.insert(appearanceBackups, {
				Appearance = child,
				OriginalParent = part,
			})
			pcall(function()
				child.Parent = nil
			end)
		elseif CONFIG.HideOriginalTextures and child:IsA("Decal") then
			table.insert(textureBackups, {
				DecalInstance = child,
				OriginalTransparency = child.Transparency,
			})
			pcall(function()
				child.Transparency = 1
			end)
		end
	end

	local faceOverlays = createFaceOverlaysForPart(part, targetKind, targetName)

	return {
		Part = part,
		OriginalColor = originalColor,
		OriginalMaterial = originalMaterial,
		OriginalUsePartColor = originalUsePartColor,
		SpecialMeshBackups = specialMeshBackups,
		AppearanceBackups = appearanceBackups,
		TextureBackups = textureBackups,
		FaceOverlays = faceOverlays,
		MinYRatio = minRatio,
		MaxYRatio = maxRatio,
	}
end

local function restorePartRecord(partRecord: PartGradientRecord)
	local overlays = partRecord.FaceOverlays
	for index = 1, #overlays do
		local overlay = overlays[index]
		if overlay.SurfaceGui then
			pcall(function()
				overlay.SurfaceGui:Destroy()
			end)
		end
	end

	local part = partRecord.Part
	if part and part.Parent ~= nil then
		pcall(function()
			part.Color = partRecord.OriginalColor
			part.Material = partRecord.OriginalMaterial
		end)

		if partRecord.OriginalUsePartColor ~= nil and part:IsA("PartOperation") then
			local savedUsePartColor = partRecord.OriginalUsePartColor
			pcall(function()
				part.UsePartColor = savedUsePartColor
			end)
		end

		for index = 1, #partRecord.SpecialMeshBackups do
			local meshBackup = partRecord.SpecialMeshBackups[index]
			if meshBackup.Mesh and meshBackup.Mesh.Parent ~= nil then
				pcall(function()
					meshBackup.Mesh.TextureId = meshBackup.OriginalTextureId
				end)
			end
		end

		for index = 1, #partRecord.AppearanceBackups do
			local appearanceBackup = partRecord.AppearanceBackups[index]
			if
				appearanceBackup.Appearance
				and appearanceBackup.OriginalParent
				and appearanceBackup.OriginalParent.Parent ~= nil
			then
				pcall(function()
					appearanceBackup.Appearance.Parent = appearanceBackup.OriginalParent
				end)
			end
		end

		for index = 1, #partRecord.TextureBackups do
			local textureBackup = partRecord.TextureBackups[index]
			if textureBackup.DecalInstance and textureBackup.DecalInstance.Parent ~= nil then
				pcall(function()
					textureBackup.DecalInstance.Transparency = textureBackup.OriginalTransparency
				end)
			end
		end
	end
end

local function removeGradientFromTarget(target: Instance)
	local existingEntry = State.ActiveEntries[target]
	if not existingEntry then
		return
	end

	State.ActiveEntries[target] = nil
	for index = 1, #existingEntry.PartRecords do
		restorePartRecord(existingEntry.PartRecords[index])
	end
end

local function applyGradientToTarget(target: Instance, targetKind: TargetKind)
	if State.ActiveEntries[target] then
		return
	end

	local ignoreIndicator = targetKind == "Locker" or CONFIG.RequireLockerChecksForJolly
	local selectedParts = collectTargetParts(target, ignoreIndicator)
	if #selectedParts == 0 then
		return
	end

	local anchorPart, localCorners, worldCorners = computeTargetOBB(target, ignoreIndicator)
	if not anchorPart or not localCorners or not worldCorners then
		return
	end

	local overallMinY = math.huge
	local overallMaxY = -math.huge

	for index = 1, #selectedParts do
		local part = selectedParts[index]
		local halfY = part.Size.Y * 0.5
		local partMinY = part.Position.Y - halfY
		local partMaxY = part.Position.Y + halfY
		if partMinY < overallMinY then
			overallMinY = partMinY
		end
		if partMaxY > overallMaxY then
			overallMaxY = partMaxY
		end
	end

	local totalSpanY = math.max(overallMaxY - overallMinY, 0.001)
	local partRecords: { PartGradientRecord } = table.create(#selectedParts)

	for index = 1, #selectedParts do
		local part = selectedParts[index]
		local halfY = part.Size.Y * 0.5
		local partMinY = part.Position.Y - halfY
		local partMaxY = part.Position.Y + halfY
		local minRatio = math.clamp((partMinY - overallMinY) / totalSpanY, 0, 1)
		local maxRatio = math.clamp((partMaxY - overallMinY) / totalSpanY, 0, 1)

		if maxRatio - minRatio < 0.05 then
			minRatio = 0
			maxRatio = 1
		end

		partRecords[index] = backupAndPreparePart(part, targetKind, target.Name, minRatio, maxRatio)
	end

	State.ActiveEntries[target] = {
		Target = target,
		TargetKind = targetKind,
		AnchorPart = anchorPart,
		LocalCorners = localCorners,
		WorldCorners = worldCorners,
		LastAnchorCFrame = anchorPart.CFrame,
		PartRecords = partRecords,
	}
end

local function rebuildGradientForTarget(target: Instance, targetKind: TargetKind)
	removeGradientFromTarget(target)
	applyGradientToTarget(target, targetKind)
end

local function disconnectLockerPromptListeners(record: LockerWatchRecord)
	if record.PromptEnabledConn then
		record.PromptEnabledConn:Disconnect()
		record.PromptEnabledConn = nil
	end
	if record.PromptAncestryConn then
		record.PromptAncestryConn:Disconnect()
		record.PromptAncestryConn = nil
	end
	record.WatchedPrompt = nil
end

local evaluateLocker: (locker: Instance) -> ()

local function syncLockerPromptConnection(record: LockerWatchRecord)
	local _, prompt = findClickableProximityPrompt(record.Locker)
	if record.WatchedPrompt == prompt then
		return
	end

	disconnectLockerPromptListeners(record)

	if prompt then
		record.WatchedPrompt = prompt
		record.PromptEnabledConn = prompt:GetPropertyChangedSignal("Enabled"):Connect(function()
			evaluateLocker(record.Locker)
		end)
		record.PromptAncestryConn = prompt.AncestryChanged:Connect(function()
			evaluateLocker(record.Locker)
		end)
	end
end

evaluateLocker = function(locker: Instance)
	local record = State.TrackedLockers[locker]
	if record then
		syncLockerPromptConnection(record)
	end

	if isValidLocker(locker, State.CurrentLockersFolder) then
		applyGradientToTarget(locker, "Locker")
	else
		removeGradientFromTarget(locker)
	end
end

local function unwatchLocker(locker: Instance)
	local record = State.TrackedLockers[locker]
	if record then
		disconnectLockerPromptListeners(record)
		record.ChildAddedConn:Disconnect()
		record.ChildRemovedConn:Disconnect()
		record.DescendantAddedConn:Disconnect()
		record.DescendantRemovingConn:Disconnect()
		record.AncestryChangedConn:Disconnect()
		State.TrackedLockers[locker] = nil
	end
	removeGradientFromTarget(locker)
end

local function watchLocker(locker: Instance)
	if State.TrackedLockers[locker] then
		evaluateLocker(locker)
		return
	end

	local childAddedConn = locker.ChildAdded:Connect(function(child: Instance)
		if child.Name == "Indicator" or child.Name == "ProximityPrompt" or child:IsA("ProximityPrompt") then
			evaluateLocker(locker)
		end
	end)

	local childRemovedConn = locker.ChildRemoved:Connect(function(child: Instance)
		if child.Name == "Indicator" or child.Name == "ProximityPrompt" or child:IsA("ProximityPrompt") then
			evaluateLocker(locker)
		end
	end)

	local descendantAddedConn = locker.DescendantAdded:Connect(function(descendant: Instance)
		if descendant:IsA("BasePart") and not isInsideIndicator(descendant, locker) then
			if isValidLocker(locker, State.CurrentLockersFolder) then
				rebuildGradientForTarget(locker, "Locker")
			end
		end
	end)

	local descendantRemovingConn = locker.DescendantRemoving:Connect(function(descendant: Instance)
		if descendant.Name == "Indicator" or descendant.Name == "ProximityPrompt" or descendant:IsA("ProximityPrompt") then
			task.defer(function()
				evaluateLocker(locker)
			end)
		elseif descendant:IsA("BasePart") and not isInsideIndicator(descendant, locker) then
			task.defer(function()
				if isValidLocker(locker, State.CurrentLockersFolder) then
					rebuildGradientForTarget(locker, "Locker")
				else
					removeGradientFromTarget(locker)
				end
			end)
		end
	end)

	local ancestryChangedConn = locker.AncestryChanged:Connect(function()
		if locker.Parent ~= State.CurrentLockersFolder then
			unwatchLocker(locker)
		else
			evaluateLocker(locker)
		end
	end)

	State.TrackedLockers[locker] = {
		Locker = locker,
		ChildAddedConn = childAddedConn,
		ChildRemovedConn = childRemovedConn,
		DescendantAddedConn = descendantAddedConn,
		DescendantRemovingConn = descendantRemovingConn,
		AncestryChangedConn = ancestryChangedConn,
		WatchedPrompt = nil,
		PromptEnabledConn = nil,
		PromptAncestryConn = nil,
	}

	evaluateLocker(locker)
end

local function bindLockersFolder(newFolder: Instance?)
	if State.CurrentLockersFolder == newFolder then
		return
	end

	if State.LockersFolderChildAddedConn then
		State.LockersFolderChildAddedConn:Disconnect()
		State.LockersFolderChildAddedConn = nil
	end

	if State.LockersFolderChildRemovedConn then
		State.LockersFolderChildRemovedConn:Disconnect()
		State.LockersFolderChildRemovedConn = nil
	end

	local staleLockers: { Instance } = {}
	for trackedLocker in pairs(State.TrackedLockers) do
		table.insert(staleLockers, trackedLocker)
	end
	for index = 1, #staleLockers do
		unwatchLocker(staleLockers[index])
	end

	local staleEntries: { Instance } = {}
	for activeTarget, activeEntry in pairs(State.ActiveEntries) do
		if activeEntry.TargetKind == "Locker" then
			table.insert(staleEntries, activeTarget)
		end
	end
	for index = 1, #staleEntries do
		removeGradientFromTarget(staleEntries[index])
	end

	State.CurrentLockersFolder = newFolder

	if not newFolder then
		return
	end

	State.LockersFolderChildAddedConn = newFolder.ChildAdded:Connect(function(child: Instance)
		watchLocker(child)
	end)

	State.LockersFolderChildRemovedConn = newFolder.ChildRemoved:Connect(function(child: Instance)
		unwatchLocker(child)
	end)

	local children = newFolder:GetChildren()
	for index = 1, #children do
		watchLocker(children[index])
	end
end

local function auditAllLockers()
	local lockersFolder = resolveLockersFolder()
	if lockersFolder ~= State.CurrentLockersFolder then
		bindLockersFolder(lockersFolder)
		return
	end

	if not lockersFolder then
		return
	end

	local children = lockersFolder:GetChildren()
	for index = 1, #children do
		local locker = children[index]
		if not State.TrackedLockers[locker] then
			watchLocker(locker)
		else
			evaluateLocker(locker)
		end
	end

	local staleLockers: { Instance } = {}
	for trackedLocker in pairs(State.TrackedLockers) do
		if trackedLocker.Parent ~= lockersFolder then
			table.insert(staleLockers, trackedLocker)
		end
	end
	for index = 1, #staleLockers do
		unwatchLocker(staleLockers[index])
	end

	local invalidEntries: { Instance } = {}
	for activeTarget, activeEntry in pairs(State.ActiveEntries) do
		if activeEntry.TargetKind == "Locker" and not isValidLocker(activeTarget, lockersFolder) then
			table.insert(invalidEntries, activeTarget)
		end
	end
	for index = 1, #invalidEntries do
		removeGradientFromTarget(invalidEntries[index])
	end
end

local function disconnectJollyPromptListeners(record: JollyWatchRecord)
	if record.PromptEnabledConn then
		record.PromptEnabledConn:Disconnect()
		record.PromptEnabledConn = nil
	end
	if record.PromptAncestryConn then
		record.PromptAncestryConn:Disconnect()
		record.PromptAncestryConn = nil
	end
	record.WatchedPrompt = nil
end

local evaluateJollyTarget: (target: Instance) -> ()

local function syncJollyPromptConnection(record: JollyWatchRecord)
	if not CONFIG.RequireLockerChecksForJolly then
		disconnectJollyPromptListeners(record)
		return
	end

	local _, prompt = findClickableProximityPrompt(record.Target)
	if record.WatchedPrompt == prompt then
		return
	end

	disconnectJollyPromptListeners(record)

	if prompt then
		record.WatchedPrompt = prompt
		record.PromptEnabledConn = prompt:GetPropertyChangedSignal("Enabled"):Connect(function()
			evaluateJollyTarget(record.Target)
		end)
		record.PromptAncestryConn = prompt.AncestryChanged:Connect(function()
			evaluateJollyTarget(record.Target)
		end)
	end
end

evaluateJollyTarget = function(target: Instance)
	local record = State.TrackedJolly[target]
	if record then
		syncJollyPromptConnection(record)
	end

	if isValidJollyTarget(target, State.CurrentJollyFolder) then
		applyGradientToTarget(target, "Jolly")
	else
		removeGradientFromTarget(target)
	end
end

local function unwatchJollyTarget(target: Instance)
	local record = State.TrackedJolly[target]
	if record then
		disconnectJollyPromptListeners(record)
		record.ChildAddedConn:Disconnect()
		record.ChildRemovedConn:Disconnect()
		record.DescendantAddedConn:Disconnect()
		record.DescendantRemovingConn:Disconnect()
		record.AncestryChangedConn:Disconnect()
		State.TrackedJolly[target] = nil
	end
	removeGradientFromTarget(target)
end

local function watchJollyTarget(target: Instance)
	if State.TrackedJolly[target] then
		evaluateJollyTarget(target)
		return
	end

	local childAddedConn = target.ChildAdded:Connect(function(child: Instance)
		if child.Name == "Indicator" or child.Name == "ProximityPrompt" or child:IsA("ProximityPrompt") then
			evaluateJollyTarget(target)
		end
	end)

	local childRemovedConn = target.ChildRemoved:Connect(function(child: Instance)
		if child.Name == "Indicator" or child.Name == "ProximityPrompt" or child:IsA("ProximityPrompt") then
			evaluateJollyTarget(target)
		end
	end)

	local descendantAddedConn = target.DescendantAdded:Connect(function(descendant: Instance)
		if descendant:IsA("BasePart") then
			if isValidJollyTarget(target, State.CurrentJollyFolder) then
				rebuildGradientForTarget(target, "Jolly")
			end
		end
	end)

	local descendantRemovingConn = target.DescendantRemoving:Connect(function(descendant: Instance)
		if descendant.Name == "Indicator" or descendant.Name == "ProximityPrompt" or descendant:IsA("ProximityPrompt") then
			task.defer(function()
				evaluateJollyTarget(target)
			end)
		elseif descendant:IsA("BasePart") then
			task.defer(function()
				if isValidJollyTarget(target, State.CurrentJollyFolder) then
					rebuildGradientForTarget(target, "Jolly")
				else
					removeGradientFromTarget(target)
				end
			end)
		end
	end)

	local ancestryChangedConn = target.AncestryChanged:Connect(function()
		if not isValidJollyTarget(target, State.CurrentJollyFolder) then
			unwatchJollyTarget(target)
		else
			evaluateJollyTarget(target)
		end
	end)

	State.TrackedJolly[target] = {
		Target = target,
		ChildAddedConn = childAddedConn,
		ChildRemovedConn = childRemovedConn,
		DescendantAddedConn = descendantAddedConn,
		DescendantRemovingConn = descendantRemovingConn,
		AncestryChangedConn = ancestryChangedConn,
		WatchedPrompt = nil,
		PromptEnabledConn = nil,
		PromptAncestryConn = nil,
	}

	evaluateJollyTarget(target)
end

local auditJollyTarget: () -> ()

local function bindJollyFolder(newFolder: Instance?)
	if State.CurrentJollyFolder == newFolder then
		return
	end

	if State.JollyFolderChildAddedConn then
		State.JollyFolderChildAddedConn:Disconnect()
		State.JollyFolderChildAddedConn = nil
	end

	if State.JollyFolderChildRemovedConn then
		State.JollyFolderChildRemovedConn:Disconnect()
		State.JollyFolderChildRemovedConn = nil
	end

	local staleJolly: { Instance } = {}
	for trackedTarget in pairs(State.TrackedJolly) do
		table.insert(staleJolly, trackedTarget)
	end
	for index = 1, #staleJolly do
		unwatchJollyTarget(staleJolly[index])
	end

	local staleEntries: { Instance } = {}
	for activeTarget, activeEntry in pairs(State.ActiveEntries) do
		if activeEntry.TargetKind == "Jolly" then
			table.insert(staleEntries, activeTarget)
		end
	end
	for index = 1, #staleEntries do
		removeGradientFromTarget(staleEntries[index])
	end

	State.CurrentJollyFolder = newFolder

	if not newFolder then
		return
	end

	State.JollyFolderChildAddedConn = newFolder.ChildAdded:Connect(function()
		task.defer(auditJollyTarget)
	end)

	State.JollyFolderChildRemovedConn = newFolder.ChildRemoved:Connect(function()
		task.defer(auditJollyTarget)
	end)

	local target = resolveJollyTarget(newFolder)
	if target then
		watchJollyTarget(target)
	end
end

auditJollyTarget = function()
	local jollyFolder = resolveJollyFolder()
	if jollyFolder ~= State.CurrentJollyFolder then
		bindJollyFolder(jollyFolder)
		return
	end

	if not jollyFolder then
		return
	end

	local currentTarget = resolveJollyTarget(jollyFolder)

	local staleJolly: { Instance } = {}
	for trackedTarget in pairs(State.TrackedJolly) do
		if trackedTarget ~= currentTarget then
			table.insert(staleJolly, trackedTarget)
		end
	end
	for index = 1, #staleJolly do
		unwatchJollyTarget(staleJolly[index])
	end

	local invalidEntries: { Instance } = {}
	for activeTarget, activeEntry in pairs(State.ActiveEntries) do
		if activeEntry.TargetKind == "Jolly" and activeTarget ~= currentTarget then
			table.insert(invalidEntries, activeTarget)
		end
	end
	for index = 1, #invalidEntries do
		removeGradientFromTarget(invalidEntries[index])
	end

	if currentTarget then
		if not State.TrackedJolly[currentTarget] then
			watchJollyTarget(currentTarget)
		else
			evaluateJollyTarget(currentTarget)
		end
	end
end

local function updateFaceOverlayGradient(
	partRecord: PartGradientRecord,
	overlay: FaceOverlayItem,
	bounds: ScreenBounds?,
	camCF: CFrame,
	halfWidth: number,
	halfHeight: number,
	focalLength: number,
	nearZ: number,
	swipePhase: number
)
	if bounds ~= nil then
		local tlWorld, trWorld, blWorld, brWorld = getFaceWorldCorners(partRecord.Part, overlay.Face)
		local tlOk, tlX, tlY = projectWorldPointToScreen(
			tlWorld,
			camCF,
			halfWidth,
			halfHeight,
			focalLength,
			nearZ
		)
		local trOk, trX, trY = projectWorldPointToScreen(
			trWorld,
			camCF,
			halfWidth,
			halfHeight,
			focalLength,
			nearZ
		)
		local blOk, blX, blY = projectWorldPointToScreen(
			blWorld,
			camCF,
			halfWidth,
			halfHeight,
			focalLength,
			nearZ
		)
		local brOk, brX, brY = projectWorldPointToScreen(
			brWorld,
			camCF,
			halfWidth,
			halfHeight,
			focalLength,
			nearZ
		)

		if tlOk and trOk and blOk and brOk then
			local invSpanX = 1 / bounds.SpanX
			local invSpanY = 1 / bounds.SpanY
			local hCycles = CONFIG.HorizontalRainbowCycles
			local vCycles = CONFIG.VerticalRainbowCycles

			local hTL = ((tlX - bounds.MinX) * invSpanX) * hCycles + ((tlY - bounds.MinY) * invSpanY) * vCycles
			local hTR = ((trX - bounds.MinX) * invSpanX) * hCycles + ((trY - bounds.MinY) * invSpanY) * vCycles
			local hBL = ((blX - bounds.MinX) * invSpanX) * hCycles + ((blY - bounds.MinY) * invSpanY) * vCycles
			local hBR = ((brX - bounds.MinX) * invSpanX) * hCycles + ((brY - bounds.MinY) * invSpanY) * vCycles

			local dHdu = ((hTR - hTL) + (hBR - hBL)) * 0.5
			local dHdv = ((hBL - hTL) + (hBR - hTR)) * 0.5
			local hCenter = (hTL + hTR + hBL + hBR) * 0.25
			local gradMag = math.sqrt(dHdu * dHdu + dHdv * dHdv)

			if gradMag > 0.0001 then
				overlay.Gradient.Rotation = math.deg(math.atan2(dHdv, dHdu))
			else
				overlay.Gradient.Rotation = CONFIG.GradientRotation
			end

			local startPhase = hCenter - 0.5 * gradMag
			local endPhase = hCenter + 0.5 * gradMag
			overlay.Gradient.Color = buildRangeGradientSequence(startPhase, endPhase, swipePhase)
			return
		end
	end

	overlay.Gradient.Rotation = CONFIG.GradientRotation
	overlay.Gradient.Color = buildFallbackPartGradientSequence(
		partRecord.MinYRatio,
		partRecord.MaxYRatio,
		swipePhase
	)
end

local function updateEntryGradient(
	entry: MeshGradientEntry,
	camCF: CFrame,
	halfWidth: number,
	halfHeight: number,
	focalLength: number,
	nearZ: number,
	viewportWidth: number,
	viewportHeight: number,
	swipePhase: number
)
	local activeGui = ensurePlayerGui()
	local bounds = computeEntryScreenBounds(
		entry,
		camCF,
		halfWidth,
		halfHeight,
		focalLength,
		nearZ,
		viewportWidth,
		viewportHeight
	)
	local partRecords = entry.PartRecords

	for recordIndex = 1, #partRecords do
		local partRecord = partRecords[recordIndex]
		local part = partRecord.Part

		if part and part:IsDescendantOf(workspace) then
			local basePhase = 0
			if bounds ~= nil then
				local centerOk, centerX, centerY = projectWorldPointToScreen(
					part.Position,
					camCF,
					halfWidth,
					halfHeight,
					focalLength,
					nearZ
				)
				if centerOk then
					local normX = (centerX - bounds.MinX) / bounds.SpanX
					local normY = (centerY - bounds.MinY) / bounds.SpanY
					basePhase = normX * CONFIG.HorizontalRainbowCycles
						+ normY * CONFIG.VerticalRainbowCycles
						- swipePhase
				else
					local midRatio = (partRecord.MinYRatio + partRecord.MaxYRatio) * 0.5
					basePhase = 0.5 * CONFIG.HorizontalRainbowCycles
						+ (1 - midRatio) * CONFIG.VerticalRainbowCycles
						- swipePhase
				end
			else
				local midRatio = (partRecord.MinYRatio + partRecord.MaxYRatio) * 0.5
				basePhase = 0.5 * CONFIG.HorizontalRainbowCycles
					+ (1 - midRatio) * CONFIG.VerticalRainbowCycles
					- swipePhase
			end

			part.Color = sampleGradientColor(basePhase)

			local overlays = partRecord.FaceOverlays
			for overlayIndex = 1, #overlays do
				local overlay = overlays[overlayIndex]
				if overlay.SurfaceGui.Parent ~= activeGui then
					overlay.SurfaceGui.Parent = activeGui
				end
				updateFaceOverlayGradient(
					partRecord,
					overlay,
					bounds,
					camCF,
					halfWidth,
					halfHeight,
					focalLength,
					nearZ,
					swipePhase
				)
			end
		end
	end
end

local function onRenderStep(deltaTime: number)
	if not State.IsRunning then
		return
	end

	State.SwipePhase = (State.SwipePhase + deltaTime * CONFIG.GradientSwipeSpeed) % 1
	State.AuditAccumulator += deltaTime

	if State.AuditAccumulator >= CONFIG.AuditIntervalSeconds then
		State.AuditAccumulator = 0
		auditAllLockers()
		auditJollyTarget()
	end

	local lockersFolder = State.CurrentLockersFolder
	if lockersFolder and not lockersFolder:IsDescendantOf(workspace) then
		bindLockersFolder(nil)
		lockersFolder = nil
	end

	local jollyFolder = State.CurrentJollyFolder
	if jollyFolder and not jollyFolder:IsDescendantOf(workspace) then
		bindJollyFolder(nil)
		jollyFolder = nil
	end

	local camera = workspace.CurrentCamera
	if not camera then
		return
	end

	local viewportSize = camera.ViewportSize
	if viewportSize.X <= 0 or viewportSize.Y <= 0 then
		return
	end

	local syncedPhase = syncPhaseFromOutlineGui(viewportSize.X, viewportSize.Y)
	if syncedPhase ~= nil then
		State.SwipePhase = syncedPhase
	end

	local camCF = camera.CFrame
	local halfWidth = viewportSize.X * 0.5
	local halfHeight = viewportSize.Y * 0.5
	local tanHalfFov = math.tan(math.rad(camera.FieldOfView * 0.5))
	local focalLength = halfHeight / tanHalfFov
	local nearZ = CONFIG.NearClipZ
	local viewportWidth = viewportSize.X
	local viewportHeight = viewportSize.Y
	local swipePhase = State.SwipePhase
	local invalidEntries: { Instance } = {}

	for activeTarget, entry in pairs(State.ActiveEntries) do
		local isValid = false
		if entry.TargetKind == "Locker" then
			isValid = isValidLocker(activeTarget, lockersFolder)
		else
			isValid = isValidJollyTarget(activeTarget, jollyFolder)
		end

		if not isValid then
			table.insert(invalidEntries, activeTarget)
		else
			updateEntryGradient(
				entry,
				camCF,
				halfWidth,
				halfHeight,
				focalLength,
				nearZ,
				viewportWidth,
				viewportHeight,
				swipePhase
			)
		end
	end

	for index = 1, #invalidEntries do
		removeGradientFromTarget(invalidEntries[index])
	end
end

local function cleanupAll()
	State.IsRunning = false

	pcall(function()
		RunService:UnbindFromRenderStep(RENDER_STEP_NAME)
	end)

	if State.DestroyingConn then
		State.DestroyingConn:Disconnect()
		State.DestroyingConn = nil
	end

	bindLockersFolder(nil)
	bindJollyFolder(nil)

	local remainingTargets: { Instance } = {}
	for activeTarget in pairs(State.ActiveEntries) do
		table.insert(remainingTargets, activeTarget)
	end
	for index = 1, #remainingTargets do
		removeGradientFromTarget(remainingTargets[index])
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

	ensurePlayerGui()
	auditAllLockers()
	auditJollyTarget()

	RunService:BindToRenderStep(
		RENDER_STEP_NAME,
		Enum.RenderPriority.Camera.Value + 2,
		onRenderStep
	)

	if currentScript then
		State.DestroyingConn = currentScript.Destroying:Connect(cleanupAll)
	end
end

startSystem()