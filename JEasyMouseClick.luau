local playersService = game:GetService("Players")
local userInputService = game:GetService("UserInputService")
local virtualInputManagerSuccess, virtualInputManagerResult = pcall(function()
	return game:GetService("VirtualInputManager")
end)
local virtualInputManager = virtualInputManagerSuccess and virtualInputManagerResult or nil
local localPlayer = playersService.LocalPlayer

local targetToolName = "Floatie"
local requireHoldingFloatie = false
local doorDetectDistance = 10
local defaultKeyCode = Enum.KeyCode.Q
local defaultVirtualKeyCode = 0x51
local doorKeyCode = Enum.KeyCode.E
local doorVirtualKeyCode = 0x45
local cleanupKey = "__RightClickQOrEDoorCleanup"

local sharedEnvironment = (type(getgenv) == "function" and getgenv()) or _G

local activeHeldKeyCode = nil
local activeHeldVirtualKeyCode = nil
local connections = {}
local characterConnections = {}

local function disconnectList(connectionList)
	for index = #connectionList, 1, -1 do
		local connection = connectionList[index]
		if connection then
			connection:Disconnect()
		end
		connectionList[index] = nil
	end
end

local function sendKeyUp()
	if activeHeldKeyCode == nil then
		return
	end

	local keyCodeToRelease = activeHeldKeyCode
	local virtualKeyToRelease = activeHeldVirtualKeyCode
	activeHeldKeyCode = nil
	activeHeldVirtualKeyCode = nil

	if virtualInputManager then
		local sentSuccess = pcall(function()
			virtualInputManager:SendKeyEvent(false, keyCodeToRelease, false, game)
		end)
		if sentSuccess then
			return
		end
	end

	if type(keyrelease) == "function" and virtualKeyToRelease ~= nil then
		pcall(keyrelease, virtualKeyToRelease)
	end
end

local function sendKeyDown(keyCode, virtualKeyCode)
	if activeHeldKeyCode ~= nil then
		sendKeyUp()
	end

	activeHeldKeyCode = keyCode
	activeHeldVirtualKeyCode = virtualKeyCode

	if virtualInputManager then
		local sentSuccess = pcall(function()
			virtualInputManager:SendKeyEvent(true, keyCode, false, game)
		end)
		if sentSuccess then
			return
		end
	end

	if type(keypress) == "function" and virtualKeyCode ~= nil then
		pcall(keypress, virtualKeyCode)
	end
end

local function isCharacterAlive(character)
	if not character then
		return false
	end

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return false
	end

	if humanoid.Health <= 0 or humanoid:GetAttribute("Died") == true then
		return false
	end

	return true
end

local function isHoldingFloatie(character)
	if not character then
		return false
	end

	local equippedTool = character:FindFirstChild(targetToolName)
	if equippedTool and equippedTool:IsA("Tool") then
		return true
	end

	for _, child in ipairs(character:GetChildren()) do
		if child:IsA("Tool") and child.Name == targetToolName then
			return true
		end
	end

	return false
end

local function getCharacterRootPosition(character)
	if not character then
		return nil
	end

	local humanoidRootPart = character:FindFirstChild("HumanoidRootPart")
	if humanoidRootPart and humanoidRootPart:IsA("BasePart") then
		return humanoidRootPart.Position
	end

	local success, pivotCFrame = pcall(function()
		return character:GetPivot()
	end)
	if success and pivotCFrame then
		return pivotCFrame.Position
	end

	return nil
end

local function getDoorsFolder()
	local areaFolder = workspace:FindFirstChild("Area")
	if not areaFolder then
		return nil
	end

	local mapFolder = areaFolder:FindFirstChild("Map")
	if not mapFolder then
		return nil
	end

	return mapFolder:FindFirstChild("Doors")
end

local function getInstanceWorldPosition(instance)
	if not instance then
		return nil
	end

	if instance:IsA("Attachment") then
		return instance.WorldPosition
	end

	if instance:IsA("BasePart") then
		return instance.Position
	end

	if instance:IsA("Model") then
		local success, pivotCFrame = pcall(function()
			return instance:GetPivot()
		end)
		if success and pivotCFrame then
			return pivotCFrame.Position
		end
	end

	return nil
end

local function isDoorWithinDistance(doorInstance, rootPosition, maxDistance)
	if not doorInstance or not rootPosition then
		return false
	end

	local checkedAnyPoint = false

	for _, child in ipairs(doorInstance:GetChildren()) do
		if child.Name == "Root" then
			local rootPoint = getInstanceWorldPosition(child)
			if rootPoint then
				checkedAnyPoint = true
				if (rootPoint - rootPosition).Magnitude <= maxDistance then
					return true
				end
			end

			for _, attachmentCandidate in ipairs(child:GetChildren()) do
				if attachmentCandidate:IsA("Attachment") then
					checkedAnyPoint = true
					if (attachmentCandidate.WorldPosition - rootPosition).Magnitude <= maxDistance then
						return true
					end
				end
			end
		end
	end

	for _, descendant in ipairs(doorInstance:GetDescendants()) do
		if descendant:IsA("ProximityPrompt") then
			local promptPoint = getInstanceWorldPosition(descendant.Parent)
			if promptPoint then
				checkedAnyPoint = true
				if (promptPoint - rootPosition).Magnitude <= maxDistance then
					return true
				end
			end
		end
	end

	if not checkedAnyPoint then
		local fallbackPoint = getInstanceWorldPosition(doorInstance)
		if fallbackPoint and (fallbackPoint - rootPosition).Magnitude <= maxDistance then
			return true
		end
	end

	return false
end

local function isNearAnyDoor(character)
	local rootPosition = getCharacterRootPosition(character)
	if not rootPosition then
		return false
	end

	local doorsFolder = getDoorsFolder()
	if not doorsFolder then
		return false
	end

	for _, doorObject in ipairs(doorsFolder:GetChildren()) do
		if isDoorWithinDistance(doorObject, rootPosition, doorDetectDistance) then
			return true
		end
	end

	return false
end

local function cleanupScript()
	sendKeyUp()
	disconnectList(connections)
	disconnectList(characterConnections)
end

local function handleInputBegan(inputObject, gameProcessedEvent)
	if gameProcessedEvent then
		return
	end

	if userInputService:GetFocusedTextBox() ~= nil then
		return
	end

	if inputObject.UserInputType ~= Enum.UserInputType.MouseButton2 then
		return
	end

	if not localPlayer then
		return
	end

	local character = localPlayer.Character
	if not isCharacterAlive(character) then
		return
	end

	if requireHoldingFloatie and not isHoldingFloatie(character) then
		return
	end

	if isNearAnyDoor(character) then
		sendKeyDown(doorKeyCode, doorVirtualKeyCode)
	else
		sendKeyDown(defaultKeyCode, defaultVirtualKeyCode)
	end
end

local function handleInputEnded(inputObject)
	if inputObject.UserInputType ~= Enum.UserInputType.MouseButton2 then
		return
	end

	if activeHeldKeyCode ~= nil then
		sendKeyUp()
	end
end

local function bindCharacter(character)
	disconnectList(characterConnections)
	sendKeyUp()

	if not character then
		return
	end

	table.insert(
		characterConnections,
		character.ChildRemoved:Connect(function(child)
			if requireHoldingFloatie and child:IsA("Tool") and child.Name == targetToolName then
				sendKeyUp()
			end
		end)
	)

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		table.insert(
			characterConnections,
			humanoid.Died:Connect(function()
				sendKeyUp()
			end)
		)
	end
end

local function initializeRightClickQOrE()
	if type(sharedEnvironment[cleanupKey]) == "function" then
		pcall(sharedEnvironment[cleanupKey])
	end

	sharedEnvironment[cleanupKey] = cleanupScript

	if not localPlayer then
		return
	end

	if localPlayer.Character then
		bindCharacter(localPlayer.Character)
	end

	table.insert(
		connections,
		localPlayer.CharacterAdded:Connect(function(character)
			bindCharacter(character)
		end)
	)

	table.insert(connections, userInputService.InputBegan:Connect(handleInputBegan))
	table.insert(connections, userInputService.InputEnded:Connect(handleInputEnded))
	table.insert(
		connections,
		userInputService.WindowFocusReleased:Connect(function()
			sendKeyUp()
		end)
	)
end

initializeRightClickQOrE()z
