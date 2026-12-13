local playersService = game:GetService("Players")
local userInputService = game:GetService("UserInputService")
local virtualInputManagerSuccess, virtualInputManagerResult = pcall(function()
	return game:GetService("VirtualInputManager")
end)
local virtualInputManager = virtualInputManagerSuccess and virtualInputManagerResult or nil
local localPlayer = playersService.LocalPlayer

local targetToolName = "Floatie"
local targetKeyCode = Enum.KeyCode.Q
local targetVirtualKeyCode = 0x51
local cleanupKey = "__FloatieLeftClickToQCleanup"

local sharedEnvironment = (type(getgenv) == "function" and getgenv()) or _G

local isQKeyHeld = false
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

local function sendQKeyDown()
	if isQKeyHeld then
		return
	end

	isQKeyHeld = true

	if virtualInputManager then
		local sentSuccess = pcall(function()
			virtualInputManager:SendKeyEvent(true, targetKeyCode, false, game)
		end)
		if sentSuccess then
			return
		end
	end

	if type(keypress) == "function" then
		pcall(keypress, targetVirtualKeyCode)
	end
end

local function sendQKeyUp()
	if not isQKeyHeld then
		return
	end

	isQKeyHeld = false

	if virtualInputManager then
		local sentSuccess = pcall(function()
			virtualInputManager:SendKeyEvent(false, targetKeyCode, false, game)
		end)
		if sentSuccess then
			return
		end
	end

	if type(keyrelease) == "function" then
		pcall(keyrelease, targetVirtualKeyCode)
	end
end

local function isHoldingFloatie()
	if not localPlayer then
		return false
	end

	local character = localPlayer.Character
	if not character then
		return false
	end

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 or humanoid:GetAttribute("Died") == true then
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

local function cleanupScript()
	sendQKeyUp()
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

	if inputObject.UserInputType ~= Enum.UserInputType.MouseButton1 then
		return
	end

	if not isHoldingFloatie() then
		return
	end

	sendQKeyDown()
end

local function handleInputEnded(inputObject)
	if inputObject.UserInputType ~= Enum.UserInputType.MouseButton1 then
		return
	end

	if isQKeyHeld then
		sendQKeyUp()
	end
end

local function bindCharacter(character)
	disconnectList(characterConnections)
	sendQKeyUp()

	if not character then
		return
	end

	table.insert(
		characterConnections,
		character.ChildRemoved:Connect(function(child)
			if child:IsA("Tool") and child.Name == targetToolName then
				sendQKeyUp()
			end
		end)
	)

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		table.insert(
			characterConnections,
			humanoid.Died:Connect(function()
				sendQKeyUp()
			end)
		)
	end
end

local function initializeFloatieClickToQ()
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
			sendQKeyUp()
		end)
	)
end

initializeFloatieClickToQ()