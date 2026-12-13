--!strict

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ProximityPromptService = game:GetService("ProximityPromptService")

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui") :: PlayerGui
local currentScript: Instance? = script
local randomGen = Random.new()

local SCREEN_GUI_NAME = "LockerHoldHudGui"
local RENDER_STEP_NAME = "LockerHoldHudRender"
local GLOBAL_CLEANUP_KEY = "__LockerHoldHudCleanup__"
local SYSTEM_ATTRIBUTE_KEY = "LockerHoldHudSystem"
local SCRIPT_MARKER_NAME = "LockerHoldHudScript"

local SYNC_OUTLINE_GUI_NAME = "LockerRainbowOutlineGui"
local SYNC_FOCUS_GUI_NAME = "LockerCameraFocusGui"
local SYNC_PHASE_ATTRIBUTE = "SwipePhase"
local SYNC_BEACON_NAME = "_PhaseSyncBeacon"
local SYNC_BEACON_DIAG_NAME = "BeaconEdge_3"
local SYNC_BEACON_MIN_X = 2
local SYNC_BEACON_MIN_Y = 2
local SYNC_BEACON_SPAN = 20
local SYNC_BEACON_THICKNESS = 2

local SPECIAL_LOCKERS_PATH: { string } = {
	"Area",
	"Map",
	"Special",
	"Lockers",
}

local LOCKER_KEYWORDS: { string } = {
	"locker",
	"wardrobe",
	"closet",
	"cabinet",
	"cupboard",
	"hide",
	"hiding",
}

local EXCLUDED_KEYWORDS: { string } = {
	"door",
	"gate",
	"drawer",
	"chest",
	"item",
	"key",
	"lever",
	"button",
}

type AnimState = "Hidden" | "PopIn" | "Active" | "PopOut"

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
	DisplayOrder = 105,
	RainbowSwipeSpeed = 0.45,
	HorizontalRainbowCycles = 0.85,
	VerticalRainbowCycles = 0.65,
	GradientKeypointCount = 16,
	TitleText = "Lockers",
	TextFont = Enum.Font.GothamBold,
	TitleTextColor = Color3.fromRGB(255, 255, 255),
	DurationTextColor = Color3.fromRGB(255, 255, 255),
	TitleTextSize = 15,
	DurationTextSize = 14,
	PanelBackgroundColor = Color3.fromRGB(0, 0, 0),
	PanelBackgroundTransparency = 0.40,
	PanelCornerRadiusPx = 8,
	PanelWidthPx = 224,
	PanelHeightPx = 54,
	PanelOffsetXFromCenterPx = 68,
	PanelOffsetYFromCenterPx = 0,
	PanelSlideOffsetPx = 14,
	TrackBackgroundColor = Color3.fromRGB(24, 24, 28),
	TrackBackgroundTransparency = 0.35,
	TrackHeightPx = 8,
	TrackCornerRadiusPx = 4,
	HoldDurationMin = 0.0,
	HoldDurationMax = 0.7,
	MinCameraDistanceStuds = 1.15,
	MaxFallbackDistanceStuds = 14,
	TriggerPulseDuration = 0.55,
	PopInDuration = 0.34,
	PopInOvershoot = 1.55,
	PopOutDuration = 0.38,
	PopOutOvershoot = 2.25,
	PopOutFadeStart = 0.38,
	BarFillLerpSpeed = 18,
	AlphaLerpSpeed = 14,
	ScaleLerpSpeed = 11,
	AuditIntervalSeconds = 0.75,
	MaxRaycastSteps = 6,
	OnlyShowWhilePressingPrompt = false,
}

type HudRig = {
	ScreenGui: ScreenGui,
	PanelFrame: Frame,
	PanelScale: UIScale,
	TitleLabel: TextLabel,
	DurationLabel: TextLabel,
	BarTrack: Frame,
	BarFill: Frame,
	BarGradient: UIGradient,
}

type PromptRecord = {
	Prompt: ProximityPrompt,
	LockerInstance: Instance,
	AncestryConn: RBXScriptConnection,
	EnabledConn: RBXScriptConnection,
	HoldDurationConn: RBXScriptConnection,
}

local State = {
	HudRig = nil :: HudRig?,
	TrackedPrompts = {} :: { [ProximityPrompt]: PromptRecord },
	LockerHoldDurations = {} :: { [Instance]: number },
	AssignedHoldDurations = {} :: { [ProximityPrompt]: number },
	ShownPrompts = {} :: { [ProximityPrompt]: boolean },
	HeldPrompts = {} :: { [ProximityPrompt]: boolean },
	HoldStartTimes = {} :: { [ProximityPrompt]: number },
	LastTriggeredPrompt = nil :: ProximityPrompt?,
	TriggerPulseEndTime = 0,
	CurrentTargetPrompt = nil :: ProximityPrompt?,
	LastTargetLocker = nil :: Instance?,
	LastTargetBoundsCF = nil :: CFrame?,
	LastTargetBoundsSize = nil :: Vector3?,
	AnimState = "Hidden" :: AnimState,
	AnimProgress = 0,
	CurrentPopScale = 0,
	CurrentVisibleAlpha = 0,
	CurrentBarRatio = 0,
	WasHoldingTarget = false,
	LastDisplayedHoldDuration = 0,
	SwipePhase = 0,
	AuditAccumulator = 0,
	DescendantAddedConn = nil :: RBXScriptConnection?,
	DescendantRemovingConn = nil :: RBXScriptConnection?,
	PromptShownConn = nil :: RBXScriptConnection?,
	PromptHiddenConn = nil :: RBXScriptConnection?,
	PromptHoldBeganConn = nil :: RBXScriptConnection?,
	PromptHoldEndedConn = nil :: RBXScriptConnection?,
	PromptTriggeredConn = nil :: RBXScriptConnection?,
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

local function stringContainsAnyKeyword(text: string, keywords: { string }): boolean
	if text == "" then
		return false
	end

	local lowerText = string.lower(text)
	for index = 1, #keywords do
		if string.find(lowerText, keywords[index], 1, true) ~= nil then
			return true
		end
	end

	return false
end

local function hasAnyBasePart(instance: Instance): boolean
	if instance:IsA("BasePart") then
		return true
	end

	local descendants = instance:GetDescendants()
	for index = 1, #descendants do
		if descendants[index]:IsA("BasePart") then
			return true
		end
	end

	return false
end

local function getSpecialLockersFolder(): Instance?
	local current: Instance = workspace
	for index = 1, #SPECIAL_LOCKERS_PATH do
		local nextChild = current:FindFirstChild(SPECIAL_LOCKERS_PATH[index])
		if not nextChild then
			return nil
		end
		current = nextChild
	end
	return current
end

local function lockerHasActiveProximityPrompt(lockerInstance: Instance): boolean
	if not lockerInstance:IsDescendantOf(workspace) then
		return false
	end

	local descendants = lockerInstance:GetDescendants()
	for index = 1, #descendants do
		local item = descendants[index]
		if item:IsA("ProximityPrompt") and item.Enabled then
			return true
		end
	end

	return false
end

local function resolveLockerInstanceForPrompt(prompt: ProximityPrompt): Instance?
	if not prompt:IsDescendantOf(workspace) then
		return nil
	end

	local specialLockersFolder = getSpecialLockersFolder()
	if specialLockersFolder and prompt:IsDescendantOf(specialLockersFolder) then
		local walk: Instance? = prompt
		while walk and walk.Parent ~= specialLockersFolder do
			walk = walk.Parent
		end
		if walk and walk.Parent == specialLockersFolder and hasAnyBasePart(walk) then
			return walk
		end
	end

	local promptMatches = stringContainsAnyKeyword(prompt.Name, LOCKER_KEYWORDS)
		or stringContainsAnyKeyword(prompt.ActionText, LOCKER_KEYWORDS)
		or stringContainsAnyKeyword(prompt.ObjectText, LOCKER_KEYWORDS)

	local bestMatchedLocker: Instance? = nil
	local fallbackModel: Model? = nil
	local fallbackPart: BasePart? = nil

	local current: Instance? = prompt.Parent
	local depth = 0
	while current and current ~= workspace and depth < 7 do
		depth += 1

		if current:IsA("Model") then
			if Players:GetPlayerFromCharacter(current) ~= nil then
				return nil
			end
			if not fallbackModel then
				fallbackModel = current
			end
		elseif current:IsA("BasePart") then
			if not fallbackPart then
				fallbackPart = current
			end
		end

		if stringContainsAnyKeyword(current.Name, LOCKER_KEYWORDS) then
			if current:IsA("Model") or current:IsA("BasePart") then
				bestMatchedLocker = current
				if current:IsA("Model") then
					break
				end
			end
		end

		current = current.Parent
	end

	if bestMatchedLocker and hasAnyBasePart(bestMatchedLocker) then
		return bestMatchedLocker
	end

	if promptMatches then
		local candidate: Instance? = fallbackModel or fallbackPart
		if candidate and hasAnyBasePart(candidate) then
			if
				stringContainsAnyKeyword(candidate.Name, EXCLUDED_KEYWORDS)
				and not stringContainsAnyKeyword(candidate.Name, LOCKER_KEYWORDS)
			then
				return nil
			end
			return candidate
		end
	end

	return nil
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

local function formatHoldDuration(seconds: number): string
	local clamped = math.max(seconds, 0)
	if clamped >= 60 then
		local minutes = math.floor(clamped / 60)
		local remSeconds = clamped - minutes * 60
		return string.format("%dm %04.1fs", minutes, remSeconds)
	end
	return string.format("%.2fs", clamped)
end

local function getOrAssignLockerHoldDuration(lockerInstance: Instance, prompt: ProximityPrompt): number
	local existingLockerDuration = State.LockerHoldDurations[lockerInstance]
	if existingLockerDuration == nil then
		local rawDuration = randomGen:NextNumber(CONFIG.HoldDurationMin, CONFIG.HoldDurationMax)
		existingLockerDuration = math.floor(rawDuration * 100 + 0.5) / 100
		State.LockerHoldDurations[lockerInstance] = existingLockerDuration
	end

	State.AssignedHoldDurations[prompt] = existingLockerDuration
	if math.abs(prompt.HoldDuration - existingLockerDuration) > 0.001 then
		prompt.HoldDuration = existingLockerDuration
	end

	return existingLockerDuration
end

local function enforceAssignedHoldDurations()
	for prompt, record in pairs(State.TrackedPrompts) do
		if prompt:IsDescendantOf(workspace) and record.LockerInstance:IsDescendantOf(workspace) then
			local assignedDuration = getOrAssignLockerHoldDuration(record.LockerInstance, prompt)
			if math.abs(prompt.HoldDuration - assignedDuration) > 0.001 then
				prompt.HoldDuration = assignedDuration
			end
		end
	end
end

local function createHudRig(): HudRig
	local existingGui = playerGui:FindFirstChild(SCREEN_GUI_NAME)
	if existingGui then
		pcall(function()
			existingGui:Destroy()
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

	local panelFrame = Instance.new("Frame")
	panelFrame.Name = "LockerHoldPanel"
	panelFrame.AnchorPoint = Vector2.new(0, 0.5)
	panelFrame.Position = UDim2.new(
		0.5,
		CONFIG.PanelOffsetXFromCenterPx,
		0.5,
		CONFIG.PanelOffsetYFromCenterPx
	)
	panelFrame.Size = UDim2.fromOffset(CONFIG.PanelWidthPx, CONFIG.PanelHeightPx)
	panelFrame.BackgroundColor3 = CONFIG.PanelBackgroundColor
	panelFrame.BackgroundTransparency = CONFIG.PanelBackgroundTransparency
	panelFrame.BorderSizePixel = 0
	panelFrame.ClipsDescendants = false
	panelFrame.Visible = false
	panelFrame.Active = false
	panelFrame:SetAttribute(SYSTEM_ATTRIBUTE_KEY, true)
	panelFrame.Parent = screenGui

	local panelCorner = Instance.new("UICorner")
	panelCorner.CornerRadius = UDim.new(0, CONFIG.PanelCornerRadiusPx)
	panelCorner.Parent = panelFrame

	local panelScale = Instance.new("UIScale")
	panelScale.Scale = 1
	panelScale.Parent = panelFrame

	local headerRow = Instance.new("Frame")
	headerRow.Name = "HeaderRow"
	headerRow.AnchorPoint = Vector2.new(0, 0)
	headerRow.Position = UDim2.new(0, 12, 0, 8)
	headerRow.Size = UDim2.new(1, -24, 0, 20)
	headerRow.BackgroundTransparency = 1
	headerRow.BorderSizePixel = 0
	headerRow.Active = false
	headerRow.Parent = panelFrame

	local titleLabel = Instance.new("TextLabel")
	titleLabel.Name = "TitleLabel"
	titleLabel.AnchorPoint = Vector2.new(0, 0.5)
	titleLabel.Position = UDim2.new(0, 0, 0.5, 0)
	titleLabel.Size = UDim2.new(0.42, 0, 1, 0)
	titleLabel.BackgroundTransparency = 1
	titleLabel.BorderSizePixel = 0
	titleLabel.Font = CONFIG.TextFont
	titleLabel.Text = CONFIG.TitleText
	titleLabel.TextColor3 = CONFIG.TitleTextColor
	titleLabel.TextSize = CONFIG.TitleTextSize
	titleLabel.TextTransparency = 0
	titleLabel.TextStrokeTransparency = 1
	titleLabel.TextXAlignment = Enum.TextXAlignment.Left
	titleLabel.TextYAlignment = Enum.TextYAlignment.Center
	titleLabel.Active = false
	titleLabel.Parent = headerRow

	local durationLabel = Instance.new("TextLabel")
	durationLabel.Name = "HoldDurationLabel"
	durationLabel.AnchorPoint = Vector2.new(1, 0.5)
	durationLabel.Position = UDim2.new(1, 0, 0.5, 0)
	durationLabel.Size = UDim2.new(0.58, 0, 1, 0)
	durationLabel.BackgroundTransparency = 1
	durationLabel.BorderSizePixel = 0
	durationLabel.Font = CONFIG.TextFont
	durationLabel.Text = "0.00s"
	durationLabel.TextColor3 = CONFIG.DurationTextColor
	durationLabel.TextSize = CONFIG.DurationTextSize
	durationLabel.TextTransparency = 0
	durationLabel.TextStrokeTransparency = 1
	durationLabel.TextXAlignment = Enum.TextXAlignment.Right
	durationLabel.TextYAlignment = Enum.TextYAlignment.Center
	durationLabel.Active = false
	durationLabel.Parent = headerRow

	local barTrack = Instance.new("Frame")
	barTrack.Name = "HoldBarTrack"
	barTrack.AnchorPoint = Vector2.new(0, 1)
	barTrack.Position = UDim2.new(0, 12, 1, -10)
	barTrack.Size = UDim2.new(1, -24, 0, CONFIG.TrackHeightPx)
	barTrack.BackgroundColor3 = CONFIG.TrackBackgroundColor
	barTrack.BackgroundTransparency = CONFIG.TrackBackgroundTransparency
	barTrack.BorderSizePixel = 0
	barTrack.ClipsDescendants = true
	barTrack.Active = false
	barTrack.Parent = panelFrame

	local trackCorner = Instance.new("UICorner")
	trackCorner.CornerRadius = UDim.new(0, CONFIG.TrackCornerRadiusPx)
	trackCorner.Parent = barTrack

	local barFill = Instance.new("Frame")
	barFill.Name = "HoldBarFill"
	barFill.AnchorPoint = Vector2.new(0, 0)
	barFill.Position = UDim2.fromScale(0, 0)
	barFill.Size = UDim2.fromScale(0, 1)
	barFill.BackgroundColor3 = Color3.new(1, 1, 1)
	barFill.BackgroundTransparency = 0
	barFill.BorderSizePixel = 0
	barFill.Visible = false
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
		ScreenGui = screenGui,
		PanelFrame = panelFrame,
		PanelScale = panelScale,
		TitleLabel = titleLabel,
		DurationLabel = durationLabel,
		BarTrack = barTrack,
		BarFill = barFill,
		BarGradient = barGradient,
	}
end

local function ensureHudRig(): HudRig
	local rig = State.HudRig
	if
		rig
		and rig.ScreenGui.Parent == playerGui
		and rig.PanelFrame.Parent == rig.ScreenGui
	then
		return rig
	end

	if rig and rig.ScreenGui then
		pcall(function()
			rig.ScreenGui:Destroy()
		end)
	end

	local newRig = createHudRig()
	State.HudRig = newRig
	return newRig
end

local function untrackPrompt(prompt: ProximityPrompt)
	local record = State.TrackedPrompts[prompt]
	if record then
		record.AncestryConn:Disconnect()
		record.EnabledConn:Disconnect()
		record.HoldDurationConn:Disconnect()
		State.TrackedPrompts[prompt] = nil
	end

	State.AssignedHoldDurations[prompt] = nil
	State.ShownPrompts[prompt] = nil
	State.HeldPrompts[prompt] = nil
	State.HoldStartTimes[prompt] = nil

	if State.CurrentTargetPrompt == prompt then
		State.CurrentTargetPrompt = nil
	end

	if State.LastTriggeredPrompt == prompt then
		State.LastTriggeredPrompt = nil
	end
end

local function trackPrompt(prompt: ProximityPrompt, forcedLockerInstance: Instance?)
	if State.TrackedPrompts[prompt] then
		local existingRecord = State.TrackedPrompts[prompt]
		getOrAssignLockerHoldDuration(existingRecord.LockerInstance, prompt)
		return
	end

	local lockerInstance = forcedLockerInstance or resolveLockerInstanceForPrompt(prompt)
	if not lockerInstance then
		return
	end

	getOrAssignLockerHoldDuration(lockerInstance, prompt)

	local ancestryConn = prompt.AncestryChanged:Connect(function()
		if not prompt:IsDescendantOf(workspace) or not prompt:IsDescendantOf(lockerInstance) then
			untrackPrompt(prompt)
		end
	end)

	local enabledConn = prompt:GetPropertyChangedSignal("Enabled"):Connect(function()
		if not prompt.Enabled then
			State.ShownPrompts[prompt] = nil
			State.HeldPrompts[prompt] = nil
			State.HoldStartTimes[prompt] = nil
			if State.LastTriggeredPrompt == prompt then
				State.LastTriggeredPrompt = nil
			end
		end
	end)

	local holdDurationConn = prompt:GetPropertyChangedSignal("HoldDuration"):Connect(function()
		local assignedDuration = State.AssignedHoldDurations[prompt]
		if assignedDuration ~= nil and math.abs(prompt.HoldDuration - assignedDuration) > 0.001 then
			prompt.HoldDuration = assignedDuration
		end
	end)

	State.TrackedPrompts[prompt] = {
		Prompt = prompt,
		LockerInstance = lockerInstance,
		AncestryConn = ancestryConn,
		EnabledConn = enabledConn,
		HoldDurationConn = holdDurationConn,
	}
end

local function scanAllLockersInMap()
	local stalePrompts: { ProximityPrompt } = {}
	for prompt, record in pairs(State.TrackedPrompts) do
		if
			not prompt:IsDescendantOf(workspace)
			or not record.LockerInstance:IsDescendantOf(workspace)
			or not prompt:IsDescendantOf(record.LockerInstance)
		then
			table.insert(stalePrompts, prompt)
		end
	end
	for index = 1, #stalePrompts do
		untrackPrompt(stalePrompts[index])
	end

	local staleLockers: { Instance } = {}
	for lockerObj in pairs(State.LockerHoldDurations) do
		if not lockerObj:IsDescendantOf(workspace) then
			table.insert(staleLockers, lockerObj)
		end
	end
	for index = 1, #staleLockers do
		State.LockerHoldDurations[staleLockers[index]] = nil
	end

	local specialLockersFolder = getSpecialLockersFolder()
	if specialLockersFolder then
		local lockerChildren = specialLockersFolder:GetChildren()
		for index = 1, #lockerChildren do
			local lockerObj = lockerChildren[index]
			if hasAnyBasePart(lockerObj) then
				local directPrompt = lockerObj:FindFirstChild("ProximityPrompt")
				if directPrompt and directPrompt:IsA("ProximityPrompt") then
					trackPrompt(directPrompt, lockerObj)
				end

				local lockerDescendants = lockerObj:GetDescendants()
				for descIndex = 1, #lockerDescendants do
					local item = lockerDescendants[descIndex]
					if item:IsA("ProximityPrompt") then
						trackPrompt(item, lockerObj)
					end
				end
			end
		end
	end

	local workspaceDescendants = workspace:GetDescendants()
	for index = 1, #workspaceDescendants do
		local item = workspaceDescendants[index]
		if item:IsA("ProximityPrompt") then
			trackPrompt(item, nil)
		end
	end
end

local function computeLockerBounds(lockerInstance: Instance): (CFrame?, Vector3?)
	if lockerInstance:IsA("BasePart") then
		return lockerInstance.CFrame, lockerInstance.Size
	end

	if lockerInstance:IsA("Model") then
		local success, boxCF, boxSize = pcall(function()
			return lockerInstance:GetBoundingBox()
		end)
		if success and boxSize and boxSize.Magnitude > 0.01 then
			return boxCF, boxSize
		end
	end

	return nil, nil
end

local function isPointInsideOBB(worldPoint: Vector3, boxCF: CFrame, boxSize: Vector3): boolean
	local localPoint = boxCF:PointToObjectSpace(worldPoint)
	local halfX = boxSize.X * 0.5 + 0.15
	local halfY = boxSize.Y * 0.5 + 0.15
	local halfZ = boxSize.Z * 0.5 + 0.15

	return math.abs(localPoint.X) <= halfX
		and math.abs(localPoint.Y) <= halfY
		and math.abs(localPoint.Z) <= halfZ
end

local function isLockerUnobstructed(
	cameraPos: Vector3,
	targetPoint: Vector3,
	lockerInstance: Instance?,
	character: Model?
): boolean
	local direction = targetPoint - cameraPos
	local totalDistance = direction.Magnitude
	if totalDistance <= 0.05 then
		return true
	end

	local ignoreList: { Instance } = {}
	if lockerInstance then
		table.insert(ignoreList, lockerInstance)
	end
	if character then
		table.insert(ignoreList, character)
	end

	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	rayParams.IgnoreWater = true

	local currentOrigin = cameraPos
	for _ = 1, CONFIG.MaxRaycastSteps do
		local remainingVector = targetPoint - currentOrigin
		if remainingVector.Magnitude <= 0.05 then
			return true
		end

		rayParams.FilterDescendantsInstances = ignoreList
		local result = workspace:Raycast(currentOrigin, remainingVector, rayParams)
		if not result then
			return true
		end

		local hitInstance = result.Instance
		if hitInstance:IsA("BasePart") then
			if hitInstance.Transparency >= 0.95 and not hitInstance.CanCollide then
				table.insert(ignoreList, hitInstance)
				currentOrigin = result.Position + remainingVector.Unit * 0.02
			else
				return false
			end
		else
			return false
		end
	end

	return false
end

local function getPromptWorldPosition(prompt: ProximityPrompt, lockerInstance: Instance): Vector3?
	local promptParent = prompt.Parent
	if promptParent then
		if promptParent:IsA("Attachment") then
			return promptParent.WorldPosition
		elseif promptParent:IsA("BasePart") then
			return promptParent.Position
		elseif promptParent:IsA("Model") then
			local boxCF = select(1, computeLockerBounds(promptParent))
			if boxCF then
				return boxCF.Position
			end
		end
	end

	local boxCF = select(1, computeLockerBounds(lockerInstance))
	if boxCF then
		return boxCF.Position
	end

	return nil
end

local function selectActiveLockerPrompt(
	character: Model?,
	cameraPos: Vector3,
	cameraLook: Vector3
): PromptRecord?
	local now = os.clock()
	local isTriggerPulseActive = State.LastTriggeredPrompt ~= nil and now <= State.TriggerPulseEndTime

	local rootPart: BasePart? = nil
	if character then
		local hrp = character:FindFirstChild("HumanoidRootPart")
		if hrp and hrp:IsA("BasePart") then
			rootPart = hrp
		elseif character.PrimaryPart then
			rootPart = character.PrimaryPart
		end
	end
	local referencePos = if rootPart then rootPart.Position else cameraPos

	local bestRecord: PromptRecord? = nil
	local bestScore = math.huge

	for prompt, record in pairs(State.TrackedPrompts) do
		local promptStillInLocker = prompt:IsDescendantOf(workspace)
			and record.LockerInstance:IsDescendantOf(workspace)
			and prompt:IsDescendantOf(record.LockerInstance)

		if not promptStillInLocker or not prompt.Enabled or not lockerHasActiveProximityPrompt(record.LockerInstance) then
			State.ShownPrompts[prompt] = nil
			State.HeldPrompts[prompt] = nil
			State.HoldStartTimes[prompt] = nil
			if State.LastTriggeredPrompt == prompt then
				State.LastTriggeredPrompt = nil
			end
		else
			local isHeld = State.HeldPrompts[prompt] == true
			local isRecentlyTriggered = isTriggerPulseActive and State.LastTriggeredPrompt == prompt
			local isShown = State.ShownPrompts[prompt] == true
			local isPressingThis = isHeld or isRecentlyTriggered

			local shouldConsider = false
			if CONFIG.OnlyShowWhilePressingPrompt then
				shouldConsider = isPressingThis
			else
				if isPressingThis or isShown then
					shouldConsider = true
				else
					local promptPos = getPromptWorldPosition(prompt, record.LockerInstance)
					if promptPos then
						local activationRange = math.min(
							math.max(prompt.MaxActivationDistance, 4),
							CONFIG.MaxFallbackDistanceStuds
						)
						if (promptPos - referencePos).Magnitude <= activationRange then
							shouldConsider = true
						end
					end
				end
			end

			if shouldConsider then
				local boxCF, boxSize = computeLockerBounds(record.LockerInstance)
				if boxCF and boxSize then
					local centerPos = boxCF.Position
					local distToCam = (centerPos - cameraPos).Magnitude
					local insideLocker = isPointInsideOBB(cameraPos, boxCF, boxSize)

					if not insideLocker and distToCam >= CONFIG.MinCameraDistanceStuds then
						local toCenter = centerPos - cameraPos
						local facingDot = toCenter.Unit:Dot(cameraLook)
						if facingDot > 0.05 then
							local unobstructed = isLockerUnobstructed(
								cameraPos,
								centerPos,
								record.LockerInstance,
								character
							)
							if unobstructed then
								local priorityOffset = 0
								if isPressingThis then
									priorityOffset = -1000
								elseif isShown then
									priorityOffset = -500
								end

								local centerAlignmentPenalty = (1 - math.clamp(facingDot, 0, 1)) * 6
								local score = priorityOffset + distToCam + centerAlignmentPenalty
								if score < bestScore then
									bestScore = score
									bestRecord = record
								end
							end
						end
					end
				end
			end
		end
	end

	return bestRecord
end

local function fadeTransparency(baseTransparency: number, alpha: number): number
	return math.clamp(1 - (1 - baseTransparency) * alpha, 0, 1)
end

local function resetHudState(rig: HudRig)
	State.AnimState = "Hidden"
	State.AnimProgress = 0
	State.CurrentPopScale = 0
	State.CurrentVisibleAlpha = 0
	State.WasHoldingTarget = false
	State.CurrentTargetPrompt = nil
	State.LastTargetLocker = nil
	State.LastTargetBoundsCF = nil
	State.LastTargetBoundsSize = nil
	rig.PanelFrame.Visible = false
end

local function updateHudVisual(
	deltaTime: number,
	camera: Camera,
	character: Model?,
	swipePhase: number,
	targetRecord: PromptRecord?
)
	local rig = ensureHudRig()
	rig.ScreenGui:SetAttribute(SYNC_PHASE_ATTRIBUTE, swipePhase)

	local camPos = camera.CFrame.Position
	local now = os.clock()

	local activeTargetRecord: PromptRecord? = targetRecord
	if
		activeTargetRecord ~= nil
		and not lockerHasActiveProximityPrompt(activeTargetRecord.LockerInstance)
	then
		activeTargetRecord = nil
	end

	if activeTargetRecord ~= nil then
		State.CurrentTargetPrompt = activeTargetRecord.Prompt
		State.LastTargetLocker = activeTargetRecord.LockerInstance
		State.LastDisplayedHoldDuration = activeTargetRecord.Prompt.HoldDuration

		local boxCF, boxSize = computeLockerBounds(activeTargetRecord.LockerInstance)
		if boxCF and boxSize then
			State.LastTargetBoundsCF = boxCF
			State.LastTargetBoundsSize = boxSize
		end

		if State.AnimState == "Hidden" then
			State.AnimState = "PopIn"
			State.AnimProgress = 0
			State.CurrentPopScale = 0
			State.CurrentVisibleAlpha = 0
			local initialSpan = math.max(CONFIG.HoldDurationMax - CONFIG.HoldDurationMin, 0.001)
			State.CurrentBarRatio = math.clamp(
				(activeTargetRecord.Prompt.HoldDuration - CONFIG.HoldDurationMin) / initialSpan,
				0,
				1
			)
		elseif State.AnimState == "PopOut" then
			State.AnimState = "PopIn"
			State.AnimProgress = math.clamp(State.CurrentPopScale, 0, 1)
		end
	else
		if State.AnimState == "PopIn" or State.AnimState == "Active" then
			State.AnimState = "PopOut"
			State.AnimProgress = 0
		end
	end

	if State.AnimState == "Hidden" then
		rig.PanelFrame.Visible = false
		return
	end

	if State.AnimState == "PopIn" then
		State.AnimProgress = math.min(State.AnimProgress + deltaTime / CONFIG.PopInDuration, 1)
		State.CurrentPopScale = math.max(easeOutBack(State.AnimProgress, CONFIG.PopInOvershoot), 0)
		State.CurrentVisibleAlpha = smoothStep(math.clamp(State.AnimProgress / 0.55, 0, 1))
		if State.AnimProgress >= 1 then
			State.AnimState = "Active"
			State.AnimProgress = 1
			State.CurrentPopScale = 1
			State.CurrentVisibleAlpha = 1
		end
	elseif State.AnimState == "Active" then
		local scaleAlpha = dampFactor(CONFIG.ScaleLerpSpeed, deltaTime)
		local visAlpha = dampFactor(CONFIG.AlphaLerpSpeed, deltaTime)
		State.CurrentPopScale = State.CurrentPopScale + (1 - State.CurrentPopScale) * scaleAlpha
		State.CurrentVisibleAlpha = State.CurrentVisibleAlpha + (1 - State.CurrentVisibleAlpha) * visAlpha
	elseif State.AnimState == "PopOut" then
		local checkCF = State.LastTargetBoundsCF
		local checkSize = State.LastTargetBoundsSize
		if checkCF and checkSize then
			local centerPos = checkCF.Position
			local insideLocker = isPointInsideOBB(camPos, checkCF, checkSize)
			local distToCam = (centerPos - camPos).Magnitude
			local unobstructed = not insideLocker
				and distToCam >= CONFIG.MinCameraDistanceStuds
				and isLockerUnobstructed(camPos, centerPos, State.LastTargetLocker, character)
			if not unobstructed then
				resetHudState(rig)
				return
			end
		end

		State.AnimProgress = math.min(State.AnimProgress + deltaTime / CONFIG.PopOutDuration, 1)
		State.CurrentPopScale = math.max(1 - easeInBack(State.AnimProgress, CONFIG.PopOutOvershoot), 0)

		if State.AnimProgress <= CONFIG.PopOutFadeStart then
			State.CurrentVisibleAlpha = 1
		else
			local fadeT = (State.AnimProgress - CONFIG.PopOutFadeStart)
				/ math.max(1 - CONFIG.PopOutFadeStart, 0.01)
			State.CurrentVisibleAlpha = 1 - smoothStep(fadeT)
		end

		if State.AnimProgress >= 1 or State.CurrentPopScale <= 0.002 or State.CurrentVisibleAlpha <= 0.002 then
			resetHudState(rig)
			return
		end
	end

	local displayDuration = if activeTargetRecord ~= nil
		then activeTargetRecord.Prompt.HoldDuration
		else State.LastDisplayedHoldDuration

	local isHoldingTarget = false
	local holdElapsed = 0
	if activeTargetRecord ~= nil then
		local activePrompt = activeTargetRecord.Prompt
		local holdStartTime = State.HoldStartTimes[activePrompt]
		if State.HeldPrompts[activePrompt] == true and holdStartTime ~= nil then
			isHoldingTarget = true
			holdElapsed = math.max(now - holdStartTime, 0)
		end
	end

	local isTriggeredTarget = activeTargetRecord ~= nil
		and State.LastTriggeredPrompt == activeTargetRecord.Prompt
		and now <= State.TriggerPulseEndTime

	local durationText = formatHoldDuration(displayDuration)
	if isHoldingTarget then
		if not State.WasHoldingTarget then
			State.CurrentBarRatio = 0
		end
		local holdProgress = if displayDuration > 0.001
			then math.clamp(holdElapsed / displayDuration, 0, 1)
			else 1
		State.CurrentBarRatio = holdProgress
		durationText = string.format(
			"%s / %s",
			formatHoldDuration(math.min(holdElapsed, displayDuration)),
			formatHoldDuration(displayDuration)
		)
	elseif isTriggeredTarget then
		State.CurrentBarRatio = 1
		durationText = formatHoldDuration(displayDuration)
	else
		local durationSpan = math.max(CONFIG.HoldDurationMax - CONFIG.HoldDurationMin, 0.001)
		local targetBarRatio = math.clamp((displayDuration - CONFIG.HoldDurationMin) / durationSpan, 0, 1)
		local barAlpha = dampFactor(CONFIG.BarFillLerpSpeed, deltaTime)
		State.CurrentBarRatio = State.CurrentBarRatio + (targetBarRatio - State.CurrentBarRatio) * barAlpha
	end
	State.WasHoldingTarget = isHoldingTarget

	local alpha = State.CurrentVisibleAlpha
	local slideOffset = (1 - alpha) * CONFIG.PanelSlideOffsetPx
	rig.PanelFrame.Position = UDim2.new(
		0.5,
		CONFIG.PanelOffsetXFromCenterPx + slideOffset,
		0.5,
		CONFIG.PanelOffsetYFromCenterPx
	)
	rig.PanelScale.Scale = math.max(State.CurrentPopScale, 0.001)
	rig.PanelFrame.Visible = true

	rig.PanelFrame.BackgroundTransparency = fadeTransparency(CONFIG.PanelBackgroundTransparency, alpha)
	rig.TitleLabel.TextTransparency = fadeTransparency(0, alpha)
	rig.DurationLabel.TextTransparency = fadeTransparency(0, alpha)
	rig.DurationLabel.Text = durationText
	rig.BarTrack.BackgroundTransparency = fadeTransparency(CONFIG.TrackBackgroundTransparency, alpha)
	rig.BarFill.BackgroundTransparency = fadeTransparency(0, alpha)
	rig.BarFill.Visible = State.CurrentBarRatio > 0.002
	rig.BarFill.Size = UDim2.fromScale(State.CurrentBarRatio, 1)
	rig.BarGradient.Color = buildBarColorSequence(swipePhase, State.CurrentBarRatio)
end

local function onRenderStep(deltaTime: number)
	if not State.IsRunning then
		return
	end

	local swipePhase = syncPhaseFromOtherScripts()

	State.AuditAccumulator += deltaTime
	if State.AuditAccumulator >= CONFIG.AuditIntervalSeconds then
		State.AuditAccumulator = 0
		scanAllLockersInMap()
		enforceAssignedHoldDurations()
	end

	local camera = workspace.CurrentCamera
	if not camera then
		return
	end

	local character = localPlayer.Character
	if character and not character:IsDescendantOf(workspace) then
		character = nil
	end

	local camCF = camera.CFrame
	local targetRecord = selectActiveLockerPrompt(
		character,
		camCF.Position,
		camCF.LookVector
	)

	updateHudVisual(deltaTime, camera, character, swipePhase, targetRecord)
end

local function cleanupAll()
	State.IsRunning = false

	pcall(function()
		RunService:UnbindFromRenderStep(RENDER_STEP_NAME)
	end)

	if State.DescendantAddedConn then
		State.DescendantAddedConn:Disconnect()
		State.DescendantAddedConn = nil
	end

	if State.DescendantRemovingConn then
		State.DescendantRemovingConn:Disconnect()
		State.DescendantRemovingConn = nil
	end

	if State.PromptShownConn then
		State.PromptShownConn:Disconnect()
		State.PromptShownConn = nil
	end

	if State.PromptHiddenConn then
		State.PromptHiddenConn:Disconnect()
		State.PromptHiddenConn = nil
	end

	if State.PromptHoldBeganConn then
		State.PromptHoldBeganConn:Disconnect()
		State.PromptHoldBeganConn = nil
	end

	if State.PromptHoldEndedConn then
		State.PromptHoldEndedConn:Disconnect()
		State.PromptHoldEndedConn = nil
	end

	if State.PromptTriggeredConn then
		State.PromptTriggeredConn:Disconnect()
		State.PromptTriggeredConn = nil
	end

	if State.DestroyingConn then
		State.DestroyingConn:Disconnect()
		State.DestroyingConn = nil
	end

	local promptsToRemove: { ProximityPrompt } = {}
	for prompt in pairs(State.TrackedPrompts) do
		table.insert(promptsToRemove, prompt)
	end
	for index = 1, #promptsToRemove do
		untrackPrompt(promptsToRemove[index])
	end

	table.clear(State.LockerHoldDurations)
	table.clear(State.AssignedHoldDurations)
	table.clear(State.HoldStartTimes)

	if State.HudRig and State.HudRig.ScreenGui then
		pcall(function()
			State.HudRig.ScreenGui:Destroy()
		end)
	end
	State.HudRig = nil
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

	ensureHudRig()
	scanAllLockersInMap()
	enforceAssignedHoldDurations()

	State.DescendantAddedConn = workspace.DescendantAdded:Connect(function(descendant: Instance)
		if descendant:IsA("ProximityPrompt") then
			trackPrompt(descendant, nil)
		end
	end)

	State.DescendantRemovingConn = workspace.DescendantRemoving:Connect(function(descendant: Instance)
		if descendant:IsA("ProximityPrompt") then
			untrackPrompt(descendant)
		end
	end)

	State.PromptShownConn = ProximityPromptService.PromptShown:Connect(function(prompt: ProximityPrompt)
		trackPrompt(prompt, nil)
		if State.TrackedPrompts[prompt] then
			State.ShownPrompts[prompt] = true
		end
	end)

	State.PromptHiddenConn = ProximityPromptService.PromptHidden:Connect(function(prompt: ProximityPrompt)
		State.ShownPrompts[prompt] = nil
		State.HeldPrompts[prompt] = nil
		State.HoldStartTimes[prompt] = nil
	end)

	State.PromptHoldBeganConn = ProximityPromptService.PromptButtonHoldBegan:Connect(function(prompt: ProximityPrompt)
		trackPrompt(prompt, nil)
		if State.TrackedPrompts[prompt] then
			State.HeldPrompts[prompt] = true
			State.HoldStartTimes[prompt] = os.clock()
		end
	end)

	State.PromptHoldEndedConn = ProximityPromptService.PromptButtonHoldEnded:Connect(function(prompt: ProximityPrompt)
		State.HeldPrompts[prompt] = nil
		State.HoldStartTimes[prompt] = nil
	end)

	State.PromptTriggeredConn = ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt)
		trackPrompt(prompt, nil)
		if State.TrackedPrompts[prompt] then
			State.HeldPrompts[prompt] = nil
			State.HoldStartTimes[prompt] = nil
			State.LastTriggeredPrompt = prompt
			State.TriggerPulseEndTime = os.clock() + CONFIG.TriggerPulseDuration
		end
	end)

	RunService:BindToRenderStep(
		RENDER_STEP_NAME,
		Enum.RenderPriority.Camera.Value + 3,
		onRenderStep
	)

	if currentScript then
		State.DestroyingConn = currentScript.Destroying:Connect(cleanupAll)
	end
end

startSystem()