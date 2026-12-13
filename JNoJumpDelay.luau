local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local localPlayer = Players.LocalPlayer

local DEFAULT_CONFIG = {
	JumpCooldown = 0.25,
	LandingCooldown = 0.05,
	AirLockDuration = 0.12,
	CheckInterval = 0.05,
	UseJumpPower = true,
	TargetJumpPower = 35.012,
	TargetJumpHeight = 3.510,
	TargetLaunchVelocityY = 37.11,
	TargetRealJumpHeight = 3.59,
	VelocityTolerance = 0.05,
	MaxAscentLockDuration = 0.30,
	CeilingCheckDistance = 3.2,
	IgnoreJumpSlowdown = true,
}

local state = {
	character = nil,
	humanoid = nil,
	rootPart = nil,
	lastLandedTime = 0,
	lastJumpTime = 0,
	lastCheckTime = 0,
	wasInAir = false,
	hasLandedSinceJump = true,
	isRestoringProperties = false,
	isStabilizingJump = false,
	jumpVelocityStartTime = 0,
	lockedLaunchVelocityY = 37.11,
	lockedEffectiveGravity = 191.8039,
	ceilingRaycastParams = nil,
	characterConnections = {},
	humanoidConnections = {},
}

local function disconnectConnectionList(connectionList)
	for index = #connectionList, 1, -1 do
		local connection = connectionList[index]
		if connection and connection.Connected then
			connection:Disconnect()
		end
		connectionList[index] = nil
	end
end

local function disconnectHumanoidConnections()
	disconnectConnectionList(state.humanoidConnections)
end

local function disconnectCharacterConnections()
	disconnectConnectionList(state.characterConnections)
end

local function buildCeilingRaycastParams(character)
	local raycastParams = RaycastParams.new()
	raycastParams.FilterType = Enum.RaycastFilterType.Exclude
	raycastParams.IgnoreWater = true
	if character then
		raycastParams.FilterDescendantsInstances = { character }
	else
		raycastParams.FilterDescendantsInstances = {}
	end
	return raycastParams
end

local function isCeilingBlocked(rootPart)
	if not rootPart or not rootPart.Parent then
		return false
	end
	if not state.ceilingRaycastParams then
		state.ceilingRaycastParams = buildCeilingRaycastParams(state.character)
	end

	local rayResult = Workspace:Raycast(
		rootPart.Position,
		Vector3.new(0, DEFAULT_CONFIG.CeilingCheckDistance, 0),
		state.ceilingRaycastParams
	)
	if rayResult and rayResult.Instance and rayResult.Instance.CanCollide then
		return true
	end

	return false
end

local function calculateEffectiveGravity()
	local launchVel = DEFAULT_CONFIG.TargetLaunchVelocityY
	local targetHeight = DEFAULT_CONFIG.TargetRealJumpHeight
	if launchVel > 0 and targetHeight > 0 then
		return (launchVel * launchVel) / (2 * targetHeight)
	end
	if Workspace.Gravity > 0 then
		return Workspace.Gravity
	end
	return 196.2
end

local function stopJumpVelocityLock()
	state.isStabilizingJump = false
end

local function startJumpVelocityLock(humanoid, rootPart)
	if not DEFAULT_CONFIG.IgnoreJumpSlowdown then
		return
	end
	if not humanoid or not humanoid.Parent or humanoid.Health <= 0 then
		return
	end
	if not rootPart or not rootPart.Parent then
		return
	end

	state.isStabilizingJump = true
	state.jumpVelocityStartTime = os.clock()
	state.lockedLaunchVelocityY = DEFAULT_CONFIG.TargetLaunchVelocityY
	state.lockedEffectiveGravity = calculateEffectiveGravity()

	local currentVel = rootPart.AssemblyLinearVelocity
	rootPart.AssemblyLinearVelocity = Vector3.new(currentVel.X, state.lockedLaunchVelocityY, currentVel.Z)
end

local function stabilizeJumpVelocity(humanoid, rootPart)
	if not DEFAULT_CONFIG.IgnoreJumpSlowdown or not state.isStabilizingJump then
		return
	end
	if not humanoid or not humanoid.Parent or humanoid.Health <= 0 then
		stopJumpVelocityLock()
		return
	end
	if not rootPart or not rootPart.Parent then
		stopJumpVelocityLock()
		return
	end

	local currentState = humanoid:GetState()
	if currentState == Enum.HumanoidStateType.Dead
		or currentState == Enum.HumanoidStateType.Seated
		or currentState == Enum.HumanoidStateType.Climbing
		or currentState == Enum.HumanoidStateType.Swimming
		or currentState == Enum.HumanoidStateType.Landed
		or currentState == Enum.HumanoidStateType.Ragdoll
		or currentState == Enum.HumanoidStateType.Physics
		or currentState == Enum.HumanoidStateType.FallingDown
	then
		stopJumpVelocityLock()
		return
	end

	local now = os.clock()
	local elapsed = now - state.jumpVelocityStartTime
	if elapsed < 0 then
		elapsed = 0
	end

	if elapsed >= DEFAULT_CONFIG.MaxAscentLockDuration then
		stopJumpVelocityLock()
		return
	end

	if isCeilingBlocked(rootPart) then
		stopJumpVelocityLock()
		return
	end

	local expectedVelY = state.lockedLaunchVelocityY - (state.lockedEffectiveGravity * elapsed)
	if expectedVelY <= 0 then
		stopJumpVelocityLock()
		return
	end

	local currentVel = rootPart.AssemblyLinearVelocity
	if math.abs(currentVel.Y - expectedVelY) > DEFAULT_CONFIG.VelocityTolerance then
		rootPart.AssemblyLinearVelocity = Vector3.new(currentVel.X, expectedVelY, currentVel.Z)
	end
end

local function canPerformOriginalJump(humanoid)
	if not humanoid or humanoid.Health <= 0 then
		return false
	end

	local currentState = humanoid:GetState()
	if currentState == Enum.HumanoidStateType.Dead then
		return false
	end
	if currentState == Enum.HumanoidStateType.Seated then
		return false
	end
	if currentState == Enum.HumanoidStateType.Physics then
		return false
	end
	if currentState == Enum.HumanoidStateType.Ragdoll then
		return false
	end
	if currentState == Enum.HumanoidStateType.FallingDown then
		return false
	end
	if currentState == Enum.HumanoidStateType.Jumping then
		return false
	end
	if currentState == Enum.HumanoidStateType.Freefall then
		return false
	end
	if currentState == Enum.HumanoidStateType.Flying then
		return false
	end
	if currentState == Enum.HumanoidStateType.PlatformStanding then
		return false
	end
	if currentState == Enum.HumanoidStateType.StrafingNoPhysics then
		return false
	end

	if currentState == Enum.HumanoidStateType.Climbing then
		return true
	end
	if currentState == Enum.HumanoidStateType.Swimming then
		return true
	end

	if state.wasInAir or not state.hasLandedSinceJump then
		return false
	end

	if humanoid.FloorMaterial ~= Enum.Material.Air then
		return true
	end

	return false
end

local function restoreDefaultJumpProperties(humanoid)
	if not humanoid or not humanoid.Parent or humanoid.Health <= 0 then
		return
	end
	if state.isRestoringProperties then
		return
	end

	state.isRestoringProperties = true

	if humanoid.UseJumpPower ~= DEFAULT_CONFIG.UseJumpPower then
		humanoid.UseJumpPower = DEFAULT_CONFIG.UseJumpPower
	end

	if DEFAULT_CONFIG.UseJumpPower then
		if math.abs(humanoid.JumpPower - DEFAULT_CONFIG.TargetJumpPower) > 0.01 then
			humanoid.JumpPower = DEFAULT_CONFIG.TargetJumpPower
		end
	else
		if math.abs(humanoid.JumpHeight - DEFAULT_CONFIG.TargetJumpHeight) > 0.01 then
			humanoid.JumpHeight = DEFAULT_CONFIG.TargetJumpHeight
		end
	end

	state.isRestoringProperties = false
end

local function restoreDefaultJumpState(humanoid)
	if not humanoid or not humanoid.Parent or humanoid.Health <= 0 then
		return
	end

	if not humanoid:GetStateEnabled(Enum.HumanoidStateType.Jumping) then
		humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, true)
	end

	restoreDefaultJumpProperties(humanoid)
end

local function bindHumanoid(character, humanoid)
	if not character or not character.Parent then
		return
	end
	if not humanoid or not humanoid:IsA("Humanoid") or not humanoid.Parent then
		return
	end
	if state.character ~= character then
		return
	end
	if state.humanoid == humanoid then
		restoreDefaultJumpState(humanoid)
		return
	end

	disconnectHumanoidConnections()

	state.humanoid = humanoid
	state.wasInAir = false
	state.hasLandedSinceJump = true
	state.lastLandedTime = os.clock()
	state.lastJumpTime = 0
	state.lastCheckTime = 0
	state.isRestoringProperties = false
	stopJumpVelocityLock()

	restoreDefaultJumpState(humanoid)

	local stateChangedConnection = humanoid.StateChanged:Connect(function(_oldState, newState)
		local now = os.clock()

		if newState == Enum.HumanoidStateType.Jumping then
			state.lastJumpTime = now
			state.wasInAir = true
			state.hasLandedSinceJump = false
			restoreDefaultJumpProperties(humanoid)
			if not state.isStabilizingJump and state.rootPart and state.rootPart.Parent then
				startJumpVelocityLock(humanoid, state.rootPart)
			end
		elseif newState == Enum.HumanoidStateType.Freefall then
			state.wasInAir = true
			state.hasLandedSinceJump = false
		elseif newState == Enum.HumanoidStateType.Landed then
			state.wasInAir = false
			state.hasLandedSinceJump = true
			state.lastLandedTime = now
			stopJumpVelocityLock()
			restoreDefaultJumpState(humanoid)
		end
	end)
	table.insert(state.humanoidConnections, stateChangedConnection)

	local stateEnabledConnection = humanoid.StateEnabledChanged:Connect(function(humanoidState, isEnabled)
		if humanoidState == Enum.HumanoidStateType.Jumping and not isEnabled then
			humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, true)
		end
	end)
	table.insert(state.humanoidConnections, stateEnabledConnection)

	local jumpPowerChangedConnection = humanoid:GetPropertyChangedSignal("JumpPower"):Connect(function()
		restoreDefaultJumpProperties(humanoid)
	end)
	table.insert(state.humanoidConnections, jumpPowerChangedConnection)

	local jumpHeightChangedConnection = humanoid:GetPropertyChangedSignal("JumpHeight"):Connect(function()
		restoreDefaultJumpProperties(humanoid)
	end)
	table.insert(state.humanoidConnections, jumpHeightChangedConnection)

	local useJumpPowerChangedConnection = humanoid:GetPropertyChangedSignal("UseJumpPower"):Connect(function()
		restoreDefaultJumpProperties(humanoid)
	end)
	table.insert(state.humanoidConnections, useJumpPowerChangedConnection)

	local diedConnection = humanoid.Died:Connect(function()
		if state.humanoid == humanoid then
			state.humanoid = nil
			state.wasInAir = false
			state.hasLandedSinceJump = true
			state.isRestoringProperties = false
			stopJumpVelocityLock()
			disconnectHumanoidConnections()
		end
	end)
	table.insert(state.humanoidConnections, diedConnection)
end

local function setupCharacter(character)
	if not character then
		return
	end

	disconnectHumanoidConnections()
	disconnectCharacterConnections()

	state.character = character
	state.humanoid = nil
	state.rootPart = nil
	state.wasInAir = false
	state.hasLandedSinceJump = true
	state.lastLandedTime = os.clock()
	state.lastJumpTime = 0
	state.lastCheckTime = 0
	state.isRestoringProperties = false
	state.ceilingRaycastParams = buildCeilingRaycastParams(character)
	stopJumpVelocityLock()

	local childAddedConnection = character.ChildAdded:Connect(function(child)
		if state.character ~= character then
			return
		end
		if child:IsA("Humanoid") then
			bindHumanoid(character, child)
		elseif child.Name == "HumanoidRootPart" and child:IsA("BasePart") then
			state.rootPart = child
		end
	end)
	table.insert(state.characterConnections, childAddedConnection)

	local existingRoot = character:FindFirstChild("HumanoidRootPart")
	if existingRoot and existingRoot:IsA("BasePart") then
		state.rootPart = existingRoot
	end

	local existingHumanoid = character:FindFirstChildOfClass("Humanoid")
	if existingHumanoid then
		bindHumanoid(character, existingHumanoid)
		return
	end

	task.spawn(function()
		local waitedHumanoid = character:WaitForChild("Humanoid", 15)
		if waitedHumanoid and waitedHumanoid:IsA("Humanoid") and state.character == character then
			bindHumanoid(character, waitedHumanoid)
		end
	end)
end

local function handleCharacterRemoving(character)
	if state.character == character then
		disconnectHumanoidConnections()
		disconnectCharacterConnections()
		state.character = nil
		state.humanoid = nil
		state.rootPart = nil
		state.wasInAir = false
		state.hasLandedSinceJump = true
		state.isRestoringProperties = false
		state.ceilingRaycastParams = nil
		stopJumpVelocityLock()
	end
end

local function syncActiveCharacter()
	local currentCharacter = localPlayer.Character
	if not currentCharacter or not currentCharacter.Parent then
		return nil, nil
	end

	if state.character ~= currentCharacter then
		setupCharacter(currentCharacter)
	end

	local humanoid = state.humanoid
	if not humanoid or not humanoid.Parent or humanoid.Parent ~= currentCharacter then
		local foundHumanoid = currentCharacter:FindFirstChildOfClass("Humanoid")
		if foundHumanoid and foundHumanoid.Health > 0 then
			bindHumanoid(currentCharacter, foundHumanoid)
			humanoid = state.humanoid
		else
			return nil, nil
		end
	end

	if not humanoid or humanoid.Health <= 0 then
		return nil, nil
	end

	local rootPart = state.rootPart
	if not rootPart or not rootPart.Parent or rootPart.Parent ~= currentCharacter then
		local foundRoot = currentCharacter:FindFirstChild("HumanoidRootPart")
		if foundRoot and foundRoot:IsA("BasePart") then
			state.rootPart = foundRoot
			rootPart = foundRoot
		else
			rootPart = nil
		end
	end

	return humanoid, rootPart
end

local function handleJumpRequest()
	local humanoid, rootPart = syncActiveCharacter()
	if not humanoid then
		return
	end

	restoreDefaultJumpState(humanoid)

	if not canPerformOriginalJump(humanoid) then
		return
	end

	local currentState = humanoid:GetState()
	local isClimbOrSwim = (currentState == Enum.HumanoidStateType.Climbing) or (currentState == Enum.HumanoidStateType.Swimming)
	local now = os.clock()
	local elapsedSinceLastJump = now - state.lastJumpTime
	local elapsedSinceLanded = now - state.lastLandedTime

	if elapsedSinceLastJump >= DEFAULT_CONFIG.JumpCooldown and (isClimbOrSwim or elapsedSinceLanded >= DEFAULT_CONFIG.LandingCooldown) then
		humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, true)
		restoreDefaultJumpProperties(humanoid)

		if humanoid:GetState() ~= Enum.HumanoidStateType.Jumping then
			state.lastJumpTime = now
			state.wasInAir = true
			state.hasLandedSinceJump = false
			humanoid.Jump = true
			humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
			if rootPart and rootPart.Parent then
				startJumpVelocityLock(humanoid, rootPart)
			end
		end
	end
end

local function handleStepped()
	local humanoid, rootPart = syncActiveCharacter()
	if not humanoid then
		return
	end

	restoreDefaultJumpProperties(humanoid)

	if rootPart then
		stabilizeJumpVelocity(humanoid, rootPart)
	end
end

local function handleHeartbeat()
	local humanoid, rootPart = syncActiveCharacter()
	if not humanoid then
		return
	end

	local now = os.clock()
	local isOnGround = humanoid.FloorMaterial ~= Enum.Material.Air
	local currentState = humanoid:GetState()
	local isAirborneState = (currentState == Enum.HumanoidStateType.Jumping) or (currentState == Enum.HumanoidStateType.Freefall)

	if rootPart and state.isStabilizingJump then
		stabilizeJumpVelocity(humanoid, rootPart)
	end

	if not isOnGround or isAirborneState then
		state.wasInAir = true
	elseif state.wasInAir or not state.hasLandedSinceJump then
		if (now - state.lastJumpTime) >= DEFAULT_CONFIG.AirLockDuration then
			state.wasInAir = false
			state.hasLandedSinceJump = true
			state.lastLandedTime = now
			stopJumpVelocityLock()
			restoreDefaultJumpState(humanoid)
		end
	end

	if (now - state.lastCheckTime) >= DEFAULT_CONFIG.CheckInterval then
		state.lastCheckTime = now
		restoreDefaultJumpState(humanoid)
	end
end

local function initialize()
	localPlayer.CharacterAdded:Connect(setupCharacter)
	localPlayer.CharacterRemoving:Connect(handleCharacterRemoving)
	UserInputService.JumpRequest:Connect(handleJumpRequest)
	RunService.Stepped:Connect(handleStepped)
	RunService.Heartbeat:Connect(handleHeartbeat)

	if localPlayer.Character then
		setupCharacter(localPlayer.Character)
	end
end

initialize()