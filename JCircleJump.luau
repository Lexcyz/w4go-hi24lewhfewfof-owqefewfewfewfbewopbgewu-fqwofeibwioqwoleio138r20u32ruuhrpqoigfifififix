--!strict

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui") :: PlayerGui
local currentScript: Instance? = script

local STORAGE_FOLDER_NAME = "PlayerJumpCircleVisuals"
local RENDER_STEP_NAME = "PlayerJumpCircleRender"
local GLOBAL_CLEANUP_KEY = "__PlayerJumpCircleCleanup__"
local SYSTEM_ATTRIBUTE_KEY = "PlayerJumpCircleSystem"

local SYNC_OUTLINE_GUI_NAME = "LockerRainbowOutlineGui"
local SYNC_PHASE_ATTRIBUTE = "SwipePhase"
local SYNC_BEACON_NAME = "_PhaseSyncBeacon"
local SYNC_BEACON_DIAG_NAME = "BeaconEdge_3"
local SYNC_BEACON_MIN_X = 2
local SYNC_BEACON_MIN_Y = 2
local SYNC_BEACON_SPAN = 20
local SYNC_BEACON_THICKNESS = 2

local MAX_RING_SCALE = 0.80
local FAR_CFRAME = CFrame.new(0, -1e6, 0)

local CONFIG = {
	-- สี Lesbian Flag ซิงค์กับสคริปต์อื่น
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

	-- ขนาดและการขยายตัวของวงกลม (studs)
	StartDiameterStuds = 1.6,
	EndDiameterStuds = 9.5,
	DurationSeconds = 0.85,

	-- ความหนาเส้นขอบ (px บน Canvas 512x512) หนาชัดและเรียวลงเนียนๆ
	StartThicknessPx = 24,
	EndThicknessPx = 11,

	-- 1.0 = สี Gradient คมชัดไม่โดน Bloom กลบเป็นสีขาว
	GlowBrightness = 1.0,
	FadeInRatio = 0.08,
	FadeOutStartRatio = 0.25,

	-- การไล่สี Gradient บนเส้นขอบวงกลม (Smooth Flow)
	RingGradientCycles = 1.5,
	GradientKeypointCount = 16,
	RainbowSwipeSpeed = 0.45,
	HorizontalRainbowCycles = 0.85,
	VerticalRainbowCycles = 0.65,
	GradientSpinDegreesPerSecond = 95,

	-- ตำแหน่งและระบบ Pool
	SurfaceOffsetStuds = 0.05,
	GroundRayLengthStuds = 12,
	JumpCooldownSeconds = 0.18,
	MaxActiveCircles = 8,
	CanvasResolution = 512,
	AlwaysOnTop = false,
}

type JumpCircleSlot = {
	Part: Part,
	Gui: SurfaceGui,
	RingFrame: Frame,
	Stroke: UIStroke,
	Gradient: UIGradient,
	Active: boolean,
	Elapsed: number,
	Duration: number,
	BaseRotation: number,
}

local State = {
	StorageFolder = nil :: Folder?,
	CachedSyncGui = nil :: ScreenGui?,
	Pool = {} :: { JumpCircleSlot },

	CurrentCharacter = nil :: Model?,
	CurrentHumanoid = nil :: Humanoid?,
	CurrentRootPart = nil :: BasePart?,
	RayParams = nil :: RaycastParams?,
	BaseIgnore = {} :: { Instance },

	CharacterAddedConn = nil :: RBXScriptConnection?,
	CharacterRemovingConn = nil :: RBXScriptConnection?,
	StateChangedConn = nil :: RBXScriptConnection?,
	JumpingConn = nil :: RBXScriptConnection?,
	DestroyingConn = nil :: RBXScriptConnection?,

	SwipePhase = 0,
	SpinAngle = 0,
	LastJumpTime = 0,
	ActiveCount = 0,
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
	if State.StorageFolder and State.StorageFolder.Parent == workspace then
		return State.StorageFolder
	end

	local existing = workspace:FindFirstChild(STORAGE_FOLDER_NAME)
	if existing then
		existing:Destroy()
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

local function buildSyncedColorSequence(swipePhase: number): ColorSequence
	local count = math.clamp(CONFIG.GradientKeypointCount, 2, 20)
	local keypoints: { ColorSequenceKeypoint } = table.create(count)
	local invDiv = 1 / (count - 1)
	local cycles = CONFIG.RingGradientCycles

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

	return ColorSequence.new(keypoints)
end

local function createCircleSlot(index: number): JumpCircleSlot
	local folder = ensureStorageFolder()
	local canvasDiameter = CONFIG.EndDiameterStuds / MAX_RING_SCALE

	local part = Instance.new("Part")
	part.Name = "JumpCircle_" .. tostring(index)
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.CastShadow = false
	part.Massless = true
	part.Transparency = 1
	part.Size = Vector3.new(canvasDiameter, 0.05, canvasDiameter)
	part.CFrame = FAR_CFRAME
	part.Parent = folder

	local gui = Instance.new("SurfaceGui")
	gui.Name = "CircleGui"
	gui.Face = Enum.NormalId.Top
	gui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	gui.CanvasSize = Vector2.new(CONFIG.CanvasResolution, CONFIG.CanvasResolution)
	gui.LightInfluence = 0
	gui.Brightness = CONFIG.GlowBrightness
	gui.AlwaysOnTop = CONFIG.AlwaysOnTop
	gui.ClipsDescendants = false
	gui.ResetOnSpawn = false
	gui.Enabled = false
	gui.Parent = part

	local ringFrame = Instance.new("Frame")
	ringFrame.Name = "Ring"
	ringFrame.AnchorPoint = Vector2.new(0.5, 0.5)
	ringFrame.Position = UDim2.fromScale(0.5, 0.5)
	ringFrame.Size = UDim2.fromScale(0.1, 0.1)
	ringFrame.BackgroundTransparency = 1
	ringFrame.BorderSizePixel = 0
	ringFrame.Parent = gui

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = ringFrame

	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.LineJoinMode = Enum.LineJoinMode.Round
	stroke.Color = Color3.new(1, 1, 1)
	stroke.Thickness = CONFIG.StartThicknessPx
	stroke.Transparency = 1
	stroke.Parent = ringFrame

	local gradient = Instance.new("UIGradient")
	gradient.Rotation = 0
	gradient.Parent = stroke

	return {
		Part = part,
		Gui = gui,
		RingFrame = ringFrame,
		Stroke = stroke,
		Gradient = gradient,
		Active = false,
		Elapsed = 0,
		Duration = CONFIG.DurationSeconds,
		BaseRotation = 0,
	}
end

local function acquireCircleSlot(): JumpCircleSlot
	local pool = State.Pool
	for i = 1, #pool do
		local slot = pool[i]
		if not slot.Active then
			return slot
		end
	end

	if #pool < CONFIG.MaxActiveCircles then
		local newSlot = createCircleSlot(#pool + 1)
		table.insert(pool, newSlot)
		return newSlot
	end

	local oldest = pool[1]
	for i = 2, #pool do
		if pool[i].Elapsed > oldest.Elapsed then
			oldest = pool[i]
		end
	end
	oldest.Active = false
	State.ActiveCount = math.max(State.ActiveCount - 1, 0)
	return oldest
end

local function computeAlignedSurfaceCFrame(position: Vector3, normal: Vector3, refLook: Vector3): CFrame
	local up = normal.Unit
	local tangent = refLook - up * refLook:Dot(up)
	if tangent.Magnitude < 1e-4 then
		local fallback = if math.abs(up.Y) < 0.9 then Vector3.yAxis else Vector3.xAxis
		tangent = fallback - up * fallback:Dot(up)
	end
	local look = tangent.Unit
	local right = look:Cross(up).Unit
	local back = right:Cross(up).Unit
	return CFrame.fromMatrix(position, right, up, back)
end

local function findJumpGroundCFrame(character: Model, rootPart: BasePart, humanoid: Humanoid): CFrame
	local rootCF = rootPart.CFrame
	local origin = rootCF.Position
	local rayDir = Vector3.new(0, -CONFIG.GroundRayLengthStuds, 0)

	local rayParams = State.RayParams
	if rayParams then
		local hitResult: RaycastResult? = nil
		local tempIgnore: { Instance }? = nil

		for _ = 1, 4 do
			local result = workspace:Raycast(origin, rayDir, rayParams)
			if not result then
				break
			end
			local hitPart = result.Instance
			if hitPart:IsA("BasePart") and (hitPart.Transparency >= 0.95 or not hitPart.CanCollide) then
				if not tempIgnore then
					tempIgnore = table.clone(State.BaseIgnore)
				end
				table.insert(tempIgnore :: { Instance }, hitPart)
				rayParams.FilterDescendantsInstances = tempIgnore :: { Instance }
			else
				hitResult = result
				break
			end
		end

		if tempIgnore then
			rayParams.FilterDescendantsInstances = State.BaseIgnore
		end

		if hitResult then
			local pos = hitResult.Position + hitResult.Normal * CONFIG.SurfaceOffsetStuds
			return computeAlignedSurfaceCFrame(pos, hitResult.Normal, rootCF.LookVector)
		end
	end

	local feetOffset = humanoid.HipHeight + rootPart.Size.Y * 0.5
	local fallbackPos = origin - Vector3.new(0, feetOffset - CONFIG.SurfaceOffsetStuds, 0)
	return computeAlignedSurfaceCFrame(fallbackPos, Vector3.yAxis, rootCF.LookVector)
end

local function spawnJumpCircle()
	if not State.IsRunning then
		return
	end

	local now = os.clock()
	if now - State.LastJumpTime < CONFIG.JumpCooldownSeconds then
		return
	end

	local character = State.CurrentCharacter
	local humanoid = State.CurrentHumanoid
	local rootPart = State.CurrentRootPart
	if not character or not humanoid or not rootPart or not character:IsDescendantOf(workspace) then
		return
	end

	State.LastJumpTime = now

	-- ซิงค์เฟสสีทันทีก่อนแสดงเฟรมแรก
	local currentPhase = syncPhaseFromOtherScripts(0)

	local slot = acquireCircleSlot()
	local canvasDiameter = CONFIG.EndDiameterStuds / MAX_RING_SCALE
	local startScale = math.clamp(CONFIG.StartDiameterStuds / canvasDiameter, 0.02, MAX_RING_SCALE)

	slot.Part.CFrame = findJumpGroundCFrame(character, rootPart, humanoid)
	slot.RingFrame.Size = UDim2.fromScale(startScale, startScale)
	slot.Stroke.Thickness = CONFIG.StartThicknessPx
	slot.Stroke.Transparency = 0.25
	slot.BaseRotation = State.SpinAngle
	slot.Gradient.Rotation = State.SpinAngle
	slot.Gradient.Color = buildSyncedColorSequence(currentPhase)
	slot.Duration = CONFIG.DurationSeconds
	slot.Elapsed = 0
	slot.Active = true
	slot.Gui.Enabled = true

	State.ActiveCount += 1
end

local function disconnectCharacterConnections()
	if State.StateChangedConn then
		State.StateChangedConn:Disconnect()
		State.StateChangedConn = nil
	end
	if State.JumpingConn then
		State.JumpingConn:Disconnect()
		State.JumpingConn = nil
	end
end

local function bindCharacter(character: Model?)
	disconnectCharacterConnections()
	State.CurrentCharacter = character
	State.CurrentHumanoid = nil
	State.CurrentRootPart = nil

	if not character then
		State.RayParams = nil
		table.clear(State.BaseIgnore)
		return
	end

	local storageFolder = ensureStorageFolder()
	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	rayParams.IgnoreWater = true
	local baseIgnore: { Instance } = { character, storageFolder }
	rayParams.FilterDescendantsInstances = baseIgnore
	State.RayParams = rayParams
	State.BaseIgnore = baseIgnore

	task.spawn(function()
		local humanoid = character:WaitForChild("Humanoid", 5)
		local rootPart = character:WaitForChild("HumanoidRootPart", 5)
		if State.CurrentCharacter ~= character or not State.IsRunning then
			return
		end
		if not humanoid or not humanoid:IsA("Humanoid") or not rootPart or not rootPart:IsA("BasePart") then
			return
		end

		State.CurrentHumanoid = humanoid
		State.CurrentRootPart = rootPart

		State.StateChangedConn = humanoid.StateChanged:Connect(function(_, newState: Enum.HumanoidStateType)
			if newState == Enum.HumanoidStateType.Jumping then
				spawnJumpCircle()
			end
		end)

		State.JumpingConn = humanoid.Jumping:Connect(function(isActive: boolean)
			if isActive then
				spawnJumpCircle()
			end
		end)
	end)
end

local function onRenderStep(deltaTime: number)
	if not State.IsRunning then
		return
	end

	if State.ActiveCount <= 0 then
		return
	end

	local dt = if deltaTime > 0.1 then 0.1 else deltaTime
	local swipePhase = syncPhaseFromOtherScripts(dt)
	State.SpinAngle = (State.SpinAngle + dt * CONFIG.GradientSpinDegreesPerSecond) % 360

	local sharedColorSeq = buildSyncedColorSequence(swipePhase)
	local canvasDiameter = CONFIG.EndDiameterStuds / MAX_RING_SCALE
	local startScale = CONFIG.StartDiameterStuds / canvasDiameter
	local endScale = MAX_RING_SCALE
	local scaleSpan = endScale - startScale
	local startThick = CONFIG.StartThicknessPx
	local thickSpan = CONFIG.EndThicknessPx - startThick
	local fadeInRatio = math.max(CONFIG.FadeInRatio, 0.001)
	local fadeOutStart = CONFIG.FadeOutStartRatio
	local fadeOutSpan = math.max(1 - fadeOutStart, 0.001)

	local pool = State.Pool
	for i = 1, #pool do
		local slot = pool[i]
		if slot.Active then
			slot.Elapsed += dt
			local t = slot.Elapsed / slot.Duration

			if t >= 1 then
				slot.Active = false
				slot.Gui.Enabled = false
				slot.Part.CFrame = FAR_CFRAME
				State.ActiveCount = math.max(State.ActiveCount - 1, 0)
			else
				local inv = 1 - t
				local easeOut = 1 - (inv * inv * inv)

				local currentScale = startScale + scaleSpan * easeOut
				slot.RingFrame.Size = UDim2.fromScale(currentScale, currentScale)
				slot.Stroke.Thickness = startThick + thickSpan * easeOut

				local transparency: number
				if t < fadeInRatio then
					local p = t / fadeInRatio
					transparency = 1 - (p * p * (3 - 2 * p))
				elseif t > fadeOutStart then
					local p = (t - fadeOutStart) / fadeOutSpan
					transparency = p * p * (3 - 2 * p)
				else
					transparency = 0
				end

				slot.Stroke.Transparency = math.clamp(transparency, 0, 1)
				slot.Gradient.Color = sharedColorSeq
				slot.Gradient.Rotation = (slot.BaseRotation + State.SpinAngle) % 360
			end
		end
	end
end

local function cleanupAll()
	State.IsRunning = false

	pcall(function()
		RunService:UnbindFromRenderStep(RENDER_STEP_NAME)
	end)

	disconnectCharacterConnections()

	if State.CharacterAddedConn then
		State.CharacterAddedConn:Disconnect()
		State.CharacterAddedConn = nil
	end
	if State.CharacterRemovingConn then
		State.CharacterRemovingConn:Disconnect()
		State.CharacterRemovingConn = nil
	end
	if State.DestroyingConn then
		State.DestroyingConn:Disconnect()
		State.DestroyingConn = nil
	end

	table.clear(State.Pool)
	State.ActiveCount = 0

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

	ensureStorageFolder()

	State.CharacterAddedConn = localPlayer.CharacterAdded:Connect(function(character: Model)
		bindCharacter(character)
	end)

	State.CharacterRemovingConn = localPlayer.CharacterRemoving:Connect(function(removingCharacter: Model)
		if State.CurrentCharacter == removingCharacter then
			bindCharacter(nil)
		end
	end)

	if localPlayer.Character then
		bindCharacter(localPlayer.Character)
	end

	RunService:BindToRenderStep(RENDER_STEP_NAME, Enum.RenderPriority.Last.Value + 2, onRenderStep)

	if currentScript then
		State.DestroyingConn = currentScript.Destroying:Connect(cleanupAll)
	end
end

startSystem()