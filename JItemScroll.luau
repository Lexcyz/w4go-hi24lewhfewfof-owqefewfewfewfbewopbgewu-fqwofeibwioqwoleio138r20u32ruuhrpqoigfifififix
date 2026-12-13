local playersService = game:GetService("Players")
local userInputService = game:GetService("UserInputService")
local contextActionService = game:GetService("ContextActionService")
local guiService = game:GetService("GuiService")
local virtualInputManagerSuccess, virtualInputManagerResult = pcall(function()
	return game:GetService("VirtualInputManager")
end)
local virtualInputManager = virtualInputManagerSuccess and virtualInputManagerResult or nil
local localPlayer = playersService.LocalPlayer

local maxSlots = 9
local scrollCooldown = 0.085
local scrollSyncLockDuration = 0.22
local internalIgnoreWindow = 0.08
local invertScrollDirection = false
local skipEmptySlots = false
local blockCameraZoom = true
local allowZoomWithCtrl = true
local useKeySimulationFallback = true
local toolbarGuiName = "GameUI"
local toolbarElementName = "Toolbar"
local scrollActionName = "MinecraftHotbarScroll9Slots"
local scrollActionPriority = Enum.ContextActionPriority.High.Value + 1000
local cleanupKey = "__MinecraftHotbarScroll9SlotsCleanup"

local slotKeyCodes = {
	[Enum.KeyCode.One] = 1,
	[Enum.KeyCode.Two] = 2,
	[Enum.KeyCode.Three] = 3,
	[Enum.KeyCode.Four] = 4,
	[Enum.KeyCode.Five] = 5,
	[Enum.KeyCode.Six] = 6,
	[Enum.KeyCode.Seven] = 7,
	[Enum.KeyCode.Eight] = 8,
	[Enum.KeyCode.Nine] = 9,
}

local keyCodeBySlot = {
	Enum.KeyCode.One,
	Enum.KeyCode.Two,
	Enum.KeyCode.Three,
	Enum.KeyCode.Four,
	Enum.KeyCode.Five,
	Enum.KeyCode.Six,
	Enum.KeyCode.Seven,
	Enum.KeyCode.Eight,
	Enum.KeyCode.Nine,
}

local slotNumberAttributeNames = {
	"Slot",
	"SlotIndex",
	"Index",
	"Number",
	"Key",
	"Order",
}

local toolNameAttributeNames = {
	"Tool",
	"ToolName",
	"Item",
	"ItemName",
}

local slotNumberLabelKeywords = {
	"key",
	"num",
	"index",
	"slot",
	"bind",
}

local iconImageKeywords = {
	"icon",
	"item",
	"tool",
	"thumb",
	"image",
}

local ignoredImageKeywords = {
	"bg",
	"back",
	"border",
	"stroke",
	"frame",
	"shadow",
	"glow",
	"select",
	"highlight",
	"vignette",
}

local sharedEnvironment = (type(getgenv) == "function" and getgenv()) or _G

local hotbarSlots = {}
local uiSlots = {}
local currentSlotIndex = 1
local currentCharacter = nil
local currentHumanoid = nil
local currentBackpack = nil
local currentPlayerGui = nil
local currentToolbar = nil
local currentSlotContainer = nil
local isInternalInteraction = false
local lastScrollTime = 0
local lastInternalActionTime = 0
local scrollSelectionToken = 0
local rebuildScheduled = false
local ownObserverFunctions = {}

local globalConnections = {}
local characterConnections = {}
local backpackConnections = {}
local playerGuiConnections = {}
local toolbarConnections = {}
local slotObserverConnections = {}

local function disconnectConnectionList(connectionList)
	for index = #connectionList, 1, -1 do
		local connection = connectionList[index]
		if connection then
			connection:Disconnect()
		end
		connectionList[index] = nil
	end
end

local function cleanupScript()
	pcall(function()
		contextActionService:UnbindAction(scrollActionName)
	end)

	disconnectConnectionList(globalConnections)
	disconnectConnectionList(characterConnections)
	disconnectConnectionList(backpackConnections)
	disconnectConnectionList(playerGuiConnections)
	disconnectConnectionList(toolbarConnections)
	disconnectConnectionList(slotObserverConnections)
	table.clear(hotbarSlots)
	table.clear(uiSlots)
	table.clear(ownObserverFunctions)
end

local function isZoomModifierHeld()
	return userInputService:IsKeyDown(Enum.KeyCode.LeftControl)
		or userInputService:IsKeyDown(Enum.KeyCode.RightControl)
end

local function isPointerOverScrollingFrame()
	if not localPlayer then
		return false
	end

	local playerGui = currentPlayerGui or localPlayer:FindFirstChildOfClass("PlayerGui")
	if not playerGui then
		return false
	end

	local mouseLocation = userInputService:GetMouseLocation()
	local guiInset = guiService:GetGuiInset()
	local guiPositionX = mouseLocation.X - guiInset.X
	local guiPositionY = mouseLocation.Y - guiInset.Y
	local guiObjects = playerGui:GetGuiObjectsAtPosition(guiPositionX, guiPositionY)

	for _, guiObject in ipairs(guiObjects) do
		if guiObject:IsA("ScrollingFrame") and guiObject.Visible and guiObject.ScrollingEnabled then
			return true
		end
	end

	return false
end

local function isToolOwned(tool)
	if not tool or not tool:IsA("Tool") then
		return false
	end

	local parent = tool.Parent
	if parent == nil then
		return false
	end

	return parent == currentBackpack or parent == currentCharacter
end

local function getOwnedTools()
	local ownedTools = {}

	if currentCharacter then
		for _, child in ipairs(currentCharacter:GetChildren()) do
			if child:IsA("Tool") then
				table.insert(ownedTools, child)
			end
		end
	end

	if currentBackpack then
		for _, child in ipairs(currentBackpack:GetChildren()) do
			if child:IsA("Tool") then
				table.insert(ownedTools, child)
			end
		end
	end

	return ownedTools
end

local function getEquippedTool()
	if not currentCharacter then
		return nil
	end

	return currentCharacter:FindFirstChildOfClass("Tool")
end

local function findToolSlot(tool)
	for slotIndex = 1, maxSlots do
		if hotbarSlots[slotIndex] == tool then
			return slotIndex
		end
	end

	return nil
end

local function assignToolToSlot(tool)
	if not tool or not tool:IsA("Tool") then
		return nil
	end

	local existingSlot = findToolSlot(tool)
	if existingSlot then
		return existingSlot
	end

	for slotIndex = 1, maxSlots do
		local storedTool = hotbarSlots[slotIndex]
		if storedTool == nil or not isToolOwned(storedTool) then
			hotbarSlots[slotIndex] = tool
			return slotIndex
		end
	end

	return nil
end

local function removeToolIfGone(tool)
	if not tool or not tool:IsA("Tool") then
		return
	end

	task.defer(function()
		if isToolOwned(tool) then
			return
		end

		local slotIndex = findToolSlot(tool)
		if slotIndex then
			hotbarSlots[slotIndex] = nil
		end
	end)
end

local function isIgnoredUiChild(instance)
	if not instance or not instance:IsA("GuiObject") then
		return true
	end

	if not instance.Visible then
		return true
	end

	local lowerName = string.lower(instance.Name)
	if string.find(lowerName, "template", 1, true) ~= nil then
		return true
	end

	return false
end

local function getExternalConnections(signal)
	local externalConnections = {}

	if type(getconnections) ~= "function" then
		return externalConnections
	end

	local success, connections = pcall(getconnections, signal)
	if not success or type(connections) ~= "table" then
		return externalConnections
	end

	for _, connection in ipairs(connections) do
		local callback = connection.Function
		if callback == nil or not ownObserverFunctions[callback] then
			table.insert(externalConnections, connection)
		end
	end

	return externalConnections
end

local function hasAnyExternalButtonSignal(button)
	if not button or not button:IsA("GuiButton") then
		return false
	end

	if #getExternalConnections(button.MouseButton1Click) > 0 then
		return true
	end

	if #getExternalConnections(button.Activated) > 0 then
		return true
	end

	if #getExternalConnections(button.MouseButton1Down) > 0 then
		return true
	end

	return false
end

local function findClickableButton(slotObject)
	if not slotObject then
		return nil
	end

	if slotObject:IsA("GuiButton") then
		if hasAnyExternalButtonSignal(slotObject) then
			return slotObject
		end

		for _, descendant in ipairs(slotObject:GetDescendants()) do
			if descendant:IsA("GuiButton") and descendant.Visible and hasAnyExternalButtonSignal(descendant) then
				return descendant
			end
		end

		return slotObject
	end

	local fallbackButton = nil
	for _, descendant in ipairs(slotObject:GetDescendants()) do
		if descendant:IsA("GuiButton") and descendant.Visible then
			if hasAnyExternalButtonSignal(descendant) then
				return descendant
			end

			if fallbackButton == nil then
				fallbackButton = descendant
			end
		end
	end

	return fallbackButton
end

local function extractSlotNumber(slotObject)
	if not slotObject then
		return nil
	end

	for _, attributeName in ipairs(slotNumberAttributeNames) do
		local attributeValue = slotObject:GetAttribute(attributeName)
		local numericAttribute = tonumber(attributeValue)
		if numericAttribute and numericAttribute >= 1 and numericAttribute <= maxSlots and numericAttribute % 1 == 0 then
			return numericAttribute
		end
	end

	local exactNameNumber = tonumber(slotObject.Name)
	if exactNameNumber and exactNameNumber >= 1 and exactNameNumber <= maxSlots and exactNameNumber % 1 == 0 then
		return exactNameNumber
	end

	local matchedDigits = string.match(slotObject.Name, "^[%a_%s%-]*(%d+)$")
	local patternNumber = tonumber(matchedDigits)
	if patternNumber and patternNumber >= 1 and patternNumber <= maxSlots and patternNumber % 1 == 0 then
		return patternNumber
	end

	for _, descendant in ipairs(slotObject:GetDescendants()) do
		if descendant:IsA("TextLabel") and descendant.Visible then
			local trimmedText = string.gsub(descendant.Text, "%s+", "")
			local labelNumber = tonumber(trimmedText)
			if labelNumber and labelNumber >= 1 and labelNumber <= maxSlots and labelNumber % 1 == 0 then
				local lowerLabelName = string.lower(descendant.Name)
				for _, keyword in ipairs(slotNumberLabelKeywords) do
					if string.find(lowerLabelName, keyword, 1, true) ~= nil then
						return labelNumber
					end
				end
			end
		end
	end

	for _, descendant in ipairs(slotObject:GetDescendants()) do
		if descendant:IsA("TextLabel") and descendant.Visible then
			local trimmedText = string.gsub(descendant.Text, "%s+", "")
			if #trimmedText == 1 then
				local labelNumber = tonumber(trimmedText)
				if labelNumber and labelNumber >= 1 and labelNumber <= maxSlots and labelNumber % 1 == 0 then
					return labelNumber
				end
			end
		end
	end

	return nil
end

local function getSlotContainerFromToolbar(toolbar)
	if not toolbar then
		return nil
	end

	local directValidChildren = {}
	for _, child in ipairs(toolbar:GetChildren()) do
		if not isIgnoredUiChild(child) then
			table.insert(directValidChildren, child)
		end
	end

	if #directValidChildren == 1 then
		local singleChild = directValidChildren[1]
		if singleChild:IsA("Frame") or singleChild:IsA("ScrollingFrame") then
			local nestedCount = 0
			for _, nestedChild in ipairs(singleChild:GetChildren()) do
				if not isIgnoredUiChild(nestedChild) then
					nestedCount = nestedCount + 1
				end
			end

			if nestedCount > 0 or singleChild:FindFirstChildOfClass("UIListLayout") or singleChild:FindFirstChildOfClass("UIGridLayout") then
				return singleChild
			end
		end
	end

	return toolbar
end

local function getUiSlotCount()
	local count = 0
	for slotIndex = 1, maxSlots do
		local slotEntry = uiSlots[slotIndex]
		if slotEntry and slotEntry.RootObject and slotEntry.RootObject.Parent then
			count = count + 1
		end
	end
	return count
end

local function hasKeywordInString(text, keywords)
	local lowerText = string.lower(text)
	for _, keyword in ipairs(keywords) do
		if string.find(lowerText, keyword, 1, true) ~= nil then
			return true
		end
	end
	return false
end

local function getToolForUiSlot(slotEntry)
	if not slotEntry or not slotEntry.RootObject or not slotEntry.RootObject.Parent then
		return nil
	end

	local rootObject = slotEntry.RootObject

	for _, descendant in ipairs(rootObject:GetDescendants()) do
		if descendant:IsA("ObjectValue") and descendant.Value and isToolOwned(descendant.Value) then
			return descendant.Value
		end
	end

	local ownedTools = getOwnedTools()
	if #ownedTools == 0 then
		return nil
	end

	for _, attributeName in ipairs(toolNameAttributeNames) do
		local attributeValue = rootObject:GetAttribute(attributeName)
		if type(attributeValue) == "string" and attributeValue ~= "" then
			local lowerAttributeValue = string.lower(attributeValue)
			for _, tool in ipairs(ownedTools) do
				if string.lower(tool.Name) == lowerAttributeValue then
					return tool
				end
			end
		end
	end

	local lowerRootName = string.lower(rootObject.Name)
	for _, tool in ipairs(ownedTools) do
		if string.lower(tool.Name) == lowerRootName then
			return tool
		end
	end

	for _, descendant in ipairs(rootObject:GetDescendants()) do
		if descendant:IsA("ImageLabel") or descendant:IsA("ImageButton") then
			if descendant.Visible and descendant.Image ~= "" then
				for _, tool in ipairs(ownedTools) do
					if tool.TextureId ~= "" and descendant.Image == tool.TextureId then
						return tool
					end
				end
			end
		elseif descendant:IsA("TextLabel") or descendant:IsA("TextButton") then
			if descendant.Visible and descendant.Text ~= "" then
				local lowerText = string.lower(descendant.Text)
				for _, tool in ipairs(ownedTools) do
					if lowerText == string.lower(tool.Name) then
						return tool
					end
				end
			end
		end
	end

	return nil
end

local function findUiSlotForTool(tool)
	if not tool or not tool:IsA("Tool") then
		return nil
	end

	for slotIndex = 1, maxSlots do
		local slotEntry = uiSlots[slotIndex]
		if slotEntry and getToolForUiSlot(slotEntry) == tool then
			return slotIndex
		end
	end

	return nil
end

local function isUiSlotOccupied(slotEntry)
	if not slotEntry or not slotEntry.RootObject or not slotEntry.RootObject.Parent then
		return false
	end

	if getToolForUiSlot(slotEntry) ~= nil then
		return true
	end

	local rootObject = slotEntry.RootObject

	for _, descendant in ipairs(rootObject:GetDescendants()) do
		if descendant:IsA("ImageLabel") and descendant.Visible and descendant.Image ~= "" and descendant.ImageTransparency < 1 then
			if hasKeywordInString(descendant.Name, iconImageKeywords)
				and not hasKeywordInString(descendant.Name, ignoredImageKeywords)
			then
				return true
			end
		elseif descendant:IsA("TextLabel") and descendant.Visible then
			local trimmedText = string.gsub(descendant.Text, "%s+", "")
			if trimmedText ~= "" and not hasKeywordInString(descendant.Name, slotNumberLabelKeywords) then
				local numericText = tonumber(trimmedText)
				if numericText == nil or numericText < 1 or numericText > maxSlots then
					return true
				end
			end
		end
	end

	local ownedTools = getOwnedTools()
	local totalUiSlots = getUiSlotCount()
	if totalUiSlots > 0 and totalUiSlots <= #ownedTools and slotEntry.Button and hasAnyExternalButtonSignal(slotEntry.Button) then
		return true
	end

	return false
end

local function triggerSignalConnections(signal)
	local externalConnections = getExternalConnections(signal)
	if #externalConnections > 0 then
		isInternalInteraction = true
		lastInternalActionTime = os.clock()
		local firedAny = false

		for _, connection in ipairs(externalConnections) do
			local fireSuccess = pcall(function()
				if type(connection.Fire) == "function" then
					connection:Fire()
				elseif type(connection.Function) == "function" then
					connection.Function()
				end
			end)

			if fireSuccess then
				firedAny = true
			end
		end

		isInternalInteraction = false
		return firedAny
	end

	if type(firesignal) == "function" and type(getconnections) ~= "function" then
		isInternalInteraction = true
		lastInternalActionTime = os.clock()
		local fireSuccess = pcall(firesignal, signal)
		isInternalInteraction = false
		return fireSuccess
	end

	return false
end

local function triggerUiButton(button)
	if not button or not button:IsA("GuiButton") or not button.Parent then
		return false
	end

	if triggerSignalConnections(button.MouseButton1Click) then
		return true
	end

	if triggerSignalConnections(button.Activated) then
		return true
	end

	if triggerSignalConnections(button.MouseButton1Down) then
		triggerSignalConnections(button.MouseButton1Up)
		return true
	end

	return false
end

local function sendSlotKeyPress(slotIndex)
	if not useKeySimulationFallback or not virtualInputManager then
		return false
	end

	local keyCode = keyCodeBySlot[slotIndex]
	if not keyCode then
		return false
	end

	isInternalInteraction = true
	lastInternalActionTime = os.clock()
	local success = pcall(function()
		virtualInputManager:SendKeyEvent(true, keyCode, false, game)
		virtualInputManager:SendKeyEvent(false, keyCode, false, game)
	end)
	isInternalInteraction = false

	return success
end

local function observeSlotButton(slotIndex, button)
	if not button or not button:IsA("GuiButton") then
		return
	end

	local function onManualClick()
		if isInternalInteraction or (os.clock() - lastInternalActionTime) < internalIgnoreWindow then
			return
		end

		currentSlotIndex = slotIndex
	end

	ownObserverFunctions[onManualClick] = true

	table.insert(slotObserverConnections, button.MouseButton1Click:Connect(onManualClick))
	table.insert(slotObserverConnections, button.Activated:Connect(onManualClick))
end

local function rebuildToolbarSlots()
	disconnectConnectionList(slotObserverConnections)
	table.clear(ownObserverFunctions)
	table.clear(uiSlots)

	if not currentToolbar or not currentToolbar.Parent then
		return
	end

	local container = getSlotContainerFromToolbar(currentToolbar)
	currentSlotContainer = container

	if not container then
		return
	end

	local discoveredEntries = {}
	for _, child in ipairs(container:GetChildren()) do
		if not isIgnoredUiChild(child) then
			local button = findClickableButton(child)
			local explicitNumber = extractSlotNumber(child)
			if button or explicitNumber then
				table.insert(discoveredEntries, {
					RootObject = child,
					Button = button,
					ExplicitNumber = explicitNumber,
					LayoutOrder = child.LayoutOrder,
					PosX = child.AbsolutePosition.X,
					PosY = child.AbsolutePosition.Y,
				})
			end
		end
	end

	table.sort(discoveredEntries, function(entryA, entryB)
		if entryA.ExplicitNumber ~= nil and entryB.ExplicitNumber ~= nil and entryA.ExplicitNumber ~= entryB.ExplicitNumber then
			return entryA.ExplicitNumber < entryB.ExplicitNumber
		end

		if entryA.LayoutOrder ~= entryB.LayoutOrder then
			return entryA.LayoutOrder < entryB.LayoutOrder
		end

		if math.abs(entryA.PosX - entryB.PosX) > 2 then
			return entryA.PosX < entryB.PosX
		end

		return entryA.PosY < entryB.PosY
	end)

	local overflowEntries = {}
	for _, entry in ipairs(discoveredEntries) do
		local explicitNumber = entry.ExplicitNumber
		if explicitNumber and explicitNumber >= 1 and explicitNumber <= maxSlots and uiSlots[explicitNumber] == nil then
			uiSlots[explicitNumber] = {
				SlotIndex = explicitNumber,
				RootObject = entry.RootObject,
				Button = entry.Button,
			}
		else
			table.insert(overflowEntries, entry)
		end
	end

	for _, entry in ipairs(overflowEntries) do
		for slotIndex = 1, maxSlots do
			if uiSlots[slotIndex] == nil then
				uiSlots[slotIndex] = {
					SlotIndex = slotIndex,
					RootObject = entry.RootObject,
					Button = entry.Button,
				}
				break
			end
		end
	end

	for slotIndex = 1, maxSlots do
		local slotEntry = uiSlots[slotIndex]
		if slotEntry and slotEntry.Button then
			observeSlotButton(slotIndex, slotEntry.Button)
		end
	end
end

local function ensureToolbarSlotsReady()
	if currentToolbar and currentToolbar.Parent and getUiSlotCount() == 0 then
		rebuildToolbarSlots()
	end
end

local function syncHotbarContainersOnly()
	for slotIndex = 1, maxSlots do
		local storedTool = hotbarSlots[slotIndex]
		if storedTool ~= nil and not isToolOwned(storedTool) then
			hotbarSlots[slotIndex] = nil
		end
	end

	if currentCharacter then
		for _, child in ipairs(currentCharacter:GetChildren()) do
			if child:IsA("Tool") then
				assignToolToSlot(child)
			end
		end
	end

	if currentBackpack then
		for _, child in ipairs(currentBackpack:GetChildren()) do
			if child:IsA("Tool") then
				assignToolToSlot(child)
			end
		end
	end
end

local function syncCurrentSlotFromEquippedTool()
	if (os.clock() - lastScrollTime) < scrollSyncLockDuration then
		return
	end

	local equippedTool = getEquippedTool()
	if not equippedTool then
		return
	end

	local matchedUiSlot = findUiSlotForTool(equippedTool)
	if matchedUiSlot then
		currentSlotIndex = matchedUiSlot
		return
	end

	if getUiSlotCount() == 0 then
		local fallbackSlot = findToolSlot(equippedTool)
		if fallbackSlot then
			currentSlotIndex = fallbackSlot
		end
	end
end

local function bindToolbar(toolbar)
	disconnectConnectionList(toolbarConnections)
	disconnectConnectionList(slotObserverConnections)
	table.clear(ownObserverFunctions)
	table.clear(uiSlots)

	currentToolbar = toolbar
	currentSlotContainer = nil

	if not toolbar then
		return
	end

	rebuildToolbarSlots()

	local function scheduleRebuild()
		if rebuildScheduled then
			return
		end

		rebuildScheduled = true
		task.defer(function()
			rebuildScheduled = false
			if currentToolbar == toolbar and toolbar.Parent ~= nil then
				rebuildToolbarSlots()
				syncCurrentSlotFromEquippedTool()
			end
		end)
	end

	table.insert(toolbarConnections, toolbar.ChildAdded:Connect(scheduleRebuild))
	table.insert(toolbarConnections, toolbar.ChildRemoved:Connect(scheduleRebuild))

	if currentSlotContainer and currentSlotContainer ~= toolbar then
		table.insert(toolbarConnections, currentSlotContainer.ChildAdded:Connect(scheduleRebuild))
		table.insert(toolbarConnections, currentSlotContainer.ChildRemoved:Connect(scheduleRebuild))
	end

	table.insert(
		toolbarConnections,
		toolbar.AncestryChanged:Connect(function(_, parent)
			if parent == nil and currentToolbar == toolbar then
				disconnectConnectionList(toolbarConnections)
				disconnectConnectionList(slotObserverConnections)
				table.clear(ownObserverFunctions)
				table.clear(uiSlots)
				currentToolbar = nil
				currentSlotContainer = nil
			end
		end)
	)
end

local function bindGameUI(gameUI)
	if not gameUI then
		return
	end

	local existingToolbar = gameUI:FindFirstChild(toolbarElementName)
	if existingToolbar then
		bindToolbar(existingToolbar)
	end

	table.insert(
		playerGuiConnections,
		gameUI.ChildAdded:Connect(function(child)
			if child.Name == toolbarElementName then
				bindToolbar(child)
			end
		end)
	)
end

local function bindPlayerGui(playerGui)
	disconnectConnectionList(playerGuiConnections)
	currentPlayerGui = playerGui

	if not playerGui then
		return
	end

	local existingGameUI = playerGui:FindFirstChild(toolbarGuiName)
	if existingGameUI then
		bindGameUI(existingGameUI)
	end

	table.insert(
		playerGuiConnections,
		playerGui.ChildAdded:Connect(function(child)
			if child.Name == toolbarGuiName then
				bindGameUI(child)
			end
		end)
	)
end

local function unequipViaToolbarOrHumanoid(selectionToken, preferredSlotIndex)
	local equippedTool = getEquippedTool()
	if not equippedTool then
		return
	end

	local activeSlotIndex = findUiSlotForTool(equippedTool) or preferredSlotIndex
	local activeUiSlot = activeSlotIndex and uiSlots[activeSlotIndex] or nil

	if activeUiSlot and activeUiSlot.Button and activeUiSlot.Button.Parent then
		triggerUiButton(activeUiSlot.Button)
	end

	task.defer(function()
		if selectionToken ~= scrollSelectionToken then
			return
		end

		if currentHumanoid and getEquippedTool() ~= nil then
			currentHumanoid:UnequipTools()
		end
	end)
end

local function selectSlot(slotIndex)
	if slotIndex < 1 or slotIndex > maxSlots then
		return
	end

	local previousSlotIndex = currentSlotIndex
	currentSlotIndex = slotIndex
	scrollSelectionToken = scrollSelectionToken + 1
	local mySelectionToken = scrollSelectionToken

	if not currentCharacter or not currentHumanoid then
		return
	end

	if currentHumanoid.Health <= 0 or currentHumanoid:GetAttribute("Died") == true then
		return
	end

	ensureToolbarSlotsReady()

	local hasToolbarUi = getUiSlotCount() > 0
	local targetUiSlot = uiSlots[slotIndex]
	local equippedTool = getEquippedTool()

	if hasToolbarUi then
		if targetUiSlot and targetUiSlot.Button and targetUiSlot.Button.Parent then
			local mappedTool = getToolForUiSlot(targetUiSlot)

			if mappedTool then
				if equippedTool == mappedTool then
					return
				end

				local triggeredUi = triggerUiButton(targetUiSlot.Button)
				if not triggeredUi then
					sendSlotKeyPress(slotIndex)
				end

				task.defer(function()
					if mySelectionToken ~= scrollSelectionToken then
						return
					end

					if currentHumanoid and isToolOwned(mappedTool) and getEquippedTool() ~= mappedTool then
						currentHumanoid:EquipTool(mappedTool)
					end
				end)
				return
			end

			if isUiSlotOccupied(targetUiSlot) then
				if previousSlotIndex == slotIndex and equippedTool ~= nil then
					return
				end

				local triggeredUi = triggerUiButton(targetUiSlot.Button)
				if not triggeredUi then
					sendSlotKeyPress(slotIndex)
				end
				return
			end

			unequipViaToolbarOrHumanoid(mySelectionToken, previousSlotIndex)
			return
		end

		unequipViaToolbarOrHumanoid(mySelectionToken, previousSlotIndex)
		return
	end

	syncHotbarContainersOnly()

	local targetTool = hotbarSlots[slotIndex]
	if targetTool and isToolOwned(targetTool) then
		if targetTool.Parent ~= currentCharacter then
			currentHumanoid:EquipTool(targetTool)
		end
		return
	end

	if targetTool ~= nil then
		hotbarSlots[slotIndex] = nil
	end

	if equippedTool ~= nil then
		currentHumanoid:UnequipTools()
	end
end

local function stepSlot(stepDirection)
	ensureToolbarSlotsReady()

	if not skipEmptySlots then
		local nextSlotIndex = ((currentSlotIndex - 1 + stepDirection) % maxSlots) + 1
		selectSlot(nextSlotIndex)
		return
	end

	local hasToolbarUi = getUiSlotCount() > 0
	if not hasToolbarUi then
		syncHotbarContainersOnly()
	end

	for offset = 1, maxSlots do
		local candidateSlot = ((currentSlotIndex - 1 + (stepDirection * offset)) % maxSlots) + 1

		if hasToolbarUi then
			local candidateUiSlot = uiSlots[candidateSlot]
			if candidateUiSlot and isUiSlotOccupied(candidateUiSlot) then
				selectSlot(candidateSlot)
				return
			end
		else
			local candidateTool = hotbarSlots[candidateSlot]
			if candidateTool and isToolOwned(candidateTool) then
				selectSlot(candidateSlot)
				return
			end
		end
	end
end

local function handleMouseWheelAction(actionName, inputState, inputObject)
	if actionName ~= scrollActionName then
		return Enum.ContextActionResult.Pass
	end

	if inputState ~= Enum.UserInputState.Change then
		return Enum.ContextActionResult.Pass
	end

	if not inputObject or inputObject.UserInputType ~= Enum.UserInputType.MouseWheel then
		return Enum.ContextActionResult.Pass
	end

	if userInputService:GetFocusedTextBox() ~= nil then
		return Enum.ContextActionResult.Pass
	end

	if allowZoomWithCtrl and isZoomModifierHeld() then
		return Enum.ContextActionResult.Pass
	end

	if isPointerOverScrollingFrame() then
		return Enum.ContextActionResult.Pass
	end

	local scrollDelta = inputObject.Position.Z
	if scrollDelta == 0 then
		return Enum.ContextActionResult.Pass
	end

	local now = os.clock()
	if (now - lastScrollTime) < scrollCooldown then
		if blockCameraZoom then
			return Enum.ContextActionResult.Sink
		end
		return Enum.ContextActionResult.Pass
	end

	lastScrollTime = now

	local stepDirection = (scrollDelta < 0) and 1 or -1
	if invertScrollDirection then
		stepDirection = -stepDirection
	end

	stepSlot(stepDirection)

	if blockCameraZoom then
		return Enum.ContextActionResult.Sink
	end

	return Enum.ContextActionResult.Pass
end

local function handleNumberKeyInput(inputObject, gameProcessedEvent)
	if isInternalInteraction or (os.clock() - lastInternalActionTime) < internalIgnoreWindow then
		return
	end

	if gameProcessedEvent then
		return
	end

	if userInputService:GetFocusedTextBox() ~= nil then
		return
	end

	local pressedSlot = slotKeyCodes[inputObject.KeyCode]
	if pressedSlot then
		currentSlotIndex = pressedSlot
	end
end

local function bindBackpack(backpack)
	disconnectConnectionList(backpackConnections)
	currentBackpack = backpack

	if not backpack then
		return
	end

	syncHotbarContainersOnly()

	table.insert(
		backpackConnections,
		backpack.ChildAdded:Connect(function(child)
			if child:IsA("Tool") then
				assignToolToSlot(child)
			end
		end)
	)

	table.insert(
		backpackConnections,
		backpack.ChildRemoved:Connect(function(child)
			if child:IsA("Tool") then
				removeToolIfGone(child)
			end
		end)
	)
end

local function bindCharacter(character)
	disconnectConnectionList(characterConnections)
	table.clear(hotbarSlots)
	currentSlotIndex = 1
	currentCharacter = character
	currentHumanoid = nil

	if not character then
		return
	end

	currentHumanoid = character:FindFirstChildOfClass("Humanoid") or character:WaitForChild("Humanoid", 10)
	syncHotbarContainersOnly()
	syncCurrentSlotFromEquippedTool()

	table.insert(
		characterConnections,
		character.ChildAdded:Connect(function(child)
			if child:IsA("Tool") then
				assignToolToSlot(child)
				syncCurrentSlotFromEquippedTool()
			elseif child:IsA("Humanoid") then
				currentHumanoid = child
			end
		end)
	)

	table.insert(
		characterConnections,
		character.ChildRemoved:Connect(function(child)
			if child:IsA("Tool") then
				removeToolIfGone(child)
			end
		end)
	)
end

local function initializeHotbarScroll()
	if type(sharedEnvironment[cleanupKey]) == "function" then
		pcall(sharedEnvironment[cleanupKey])
	end

	sharedEnvironment[cleanupKey] = cleanupScript

	if not localPlayer then
		return
	end

	local existingPlayerGui = localPlayer:FindFirstChildOfClass("PlayerGui") or localPlayer:WaitForChild("PlayerGui", 15)
	if existingPlayerGui then
		bindPlayerGui(existingPlayerGui)
	end

	local existingBackpack = localPlayer:FindFirstChildOfClass("Backpack")
	if existingBackpack then
		bindBackpack(existingBackpack)
	end

	if localPlayer.Character then
		bindCharacter(localPlayer.Character)
	end

	table.insert(
		globalConnections,
		localPlayer.ChildAdded:Connect(function(child)
			if child:IsA("Backpack") then
				bindBackpack(child)
			elseif child:IsA("PlayerGui") then
				bindPlayerGui(child)
			end
		end)
	)

	table.insert(
		globalConnections,
		localPlayer.CharacterAdded:Connect(function(character)
			bindCharacter(character)
			local updatedBackpack = localPlayer:FindFirstChildOfClass("Backpack")
			if updatedBackpack then
				bindBackpack(updatedBackpack)
			end
		end)
	)

	table.insert(globalConnections, userInputService.InputBegan:Connect(handleNumberKeyInput))

	contextActionService:BindActionAtPriority(
		scrollActionName,
		handleMouseWheelAction,
		false,
		scrollActionPriority,
		Enum.UserInputType.MouseWheel
	)
end

initializeHotbarScroll()