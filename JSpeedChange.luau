local playersService = game:GetService("Players")
local localPlayer = playersService.LocalPlayer

local alicesFolderName = "Alices"
local studentsFolderName = "Students"
local aliceArmObjectName = "AliceArmRework?"
local phase2ObjectName = "Phase2Shiftlock"
local runSpeedPropertyName = "RunSpeed"

local defaultRunSpeed = 31
local alicePhase1RunSpeed = 32
local alicePhase2RunSpeed = 37.70
local onlyLocalPlayerStudent = false
local cleanupKey = "__AliceBasedStudentRunSpeedCleanup"

local sharedEnvironment = (type(getgenv) == "function" and getgenv()) or _G

local currentAlicesFolder = nil
local currentStudentsFolder = nil
local currentTargetRunSpeed = defaultRunSpeed
local updateScheduled = false

local globalConnections = {}
local alicesFolderConnections = {}
local aliceEntityConnections = {}
local studentsFolderConnections = {}
local studentEntityConnections = {}

local function disconnectConnectionList(connectionList)
	for index = #connectionList, 1, -1 do
		local connection = connectionList[index]
		if connection then
			connection:Disconnect()
		end
		connectionList[index] = nil
	end
end

local function disconnectEntityMap(entityMap)
	for entity, entityConnections in pairs(entityMap) do
		disconnectConnectionList(entityConnections)
		entityMap[entity] = nil
	end
end

local function cleanupScript()
	disconnectConnectionList(globalConnections)
	disconnectConnectionList(alicesFolderConnections)
	disconnectEntityMap(aliceEntityConnections)
	disconnectConnectionList(studentsFolderConnections)
	disconnectEntityMap(studentEntityConnections)
	currentAlicesFolder = nil
	currentStudentsFolder = nil
	updateScheduled = false
end

local function hasNamedMarker(instance, markerName)
	if not instance or not instance.Parent then
		return false
	end

	if instance:FindFirstChild(markerName, true) ~= nil then
		return true
	end

	local attributeValue = instance:GetAttribute(markerName)
	if attributeValue ~= nil and attributeValue ~= false then
		return true
	end

	return false
end

local function determineTargetRunSpeed()
	local alicesFolder = currentAlicesFolder or workspace:FindFirstChild(alicesFolderName)
	if not alicesFolder then
		return defaultRunSpeed
	end

	local aliceChildren = alicesFolder:GetChildren()
	if #aliceChildren == 0 then
		return defaultRunSpeed
	end

	local foundAliceArm = false

	for _, aliceCharacter in ipairs(aliceChildren) do
		if hasNamedMarker(aliceCharacter, phase2ObjectName) then
			return alicePhase2RunSpeed
		end

		if hasNamedMarker(aliceCharacter, aliceArmObjectName) then
			foundAliceArm = true
		end
	end

	if foundAliceArm then
		return alicePhase1RunSpeed
	end

	return defaultRunSpeed
end

local function setAttributeIfDifferent(targetInstance, attributeName, targetSpeed)
	if not targetInstance or not targetInstance.Parent then
		return
	end

	local currentValue = targetInstance:GetAttribute(attributeName)
	if type(currentValue) ~= "number" or math.abs(currentValue - targetSpeed) > 0.0001 then
		targetInstance:SetAttribute(attributeName, targetSpeed)
	end
end

local function setValueObjectIfDifferent(valueObject, targetSpeed)
	if not valueObject or not valueObject.Parent then
		return
	end

	if valueObject:IsA("NumberValue") then
		if math.abs(valueObject.Value - targetSpeed) > 0.0001 then
			valueObject.Value = targetSpeed
		end
		return
	end

	if valueObject:IsA("IntValue") then
		local roundedSpeed = math.round(targetSpeed)
		if valueObject.Value ~= roundedSpeed then
			valueObject.Value = roundedSpeed
		end
	end
end

local function applyRunSpeedToStudent(studentCharacter, targetSpeed)
	if not studentCharacter or not studentCharacter.Parent then
		return
	end

	if onlyLocalPlayerStudent and localPlayer and studentCharacter.Name ~= localPlayer.Name then
		return
	end

	local appliedExistingTarget = false

	if studentCharacter:GetAttribute(runSpeedPropertyName) ~= nil then
		setAttributeIfDifferent(studentCharacter, runSpeedPropertyName, targetSpeed)
		appliedExistingTarget = true
	end

	local humanoid = studentCharacter:FindFirstChildOfClass("Humanoid")
	if humanoid and humanoid:GetAttribute(runSpeedPropertyName) ~= nil then
		setAttributeIfDifferent(humanoid, runSpeedPropertyName, targetSpeed)
		appliedExistingTarget = true
	end

	for _, descendant in ipairs(studentCharacter:GetDescendants()) do
		if (descendant:IsA("NumberValue") or descendant:IsA("IntValue")) and descendant.Name == runSpeedPropertyName then
			setValueObjectIfDifferent(descendant, targetSpeed)
			appliedExistingTarget = true
		elseif descendant:GetAttribute(runSpeedPropertyName) ~= nil then
			setAttributeIfDifferent(descendant, runSpeedPropertyName, targetSpeed)
			appliedExistingTarget = true
		end
	end

	if not appliedExistingTarget then
		setAttributeIfDifferent(studentCharacter, runSpeedPropertyName, targetSpeed)
	end
end

local function updateAllStudentRunSpeeds()
	currentTargetRunSpeed = determineTargetRunSpeed()

	local studentsFolder = currentStudentsFolder or workspace:FindFirstChild(studentsFolderName)
	if not studentsFolder then
		return
	end

	for _, studentCharacter in ipairs(studentsFolder:GetChildren()) do
		applyRunSpeedToStudent(studentCharacter, currentTargetRunSpeed)
	end
end

local function scheduleRunSpeedUpdate()
	if updateScheduled then
		return
	end

	updateScheduled = true
	task.defer(function()
		updateScheduled = false
		updateAllStudentRunSpeeds()
	end)
end

local function unwatchAliceCharacter(aliceCharacter)
	local existingConnections = aliceEntityConnections[aliceCharacter]
	if existingConnections then
		disconnectConnectionList(existingConnections)
		aliceEntityConnections[aliceCharacter] = nil
	end
end

local function watchAliceCharacter(aliceCharacter)
	if not aliceCharacter or aliceEntityConnections[aliceCharacter] then
		return
	end

	local entityConnections = {}
	aliceEntityConnections[aliceCharacter] = entityConnections

	table.insert(
		entityConnections,
		aliceCharacter.ChildAdded:Connect(function(child)
			if child.Name == aliceArmObjectName or child.Name == phase2ObjectName then
				scheduleRunSpeedUpdate()
			end
		end)
	)

	table.insert(
		entityConnections,
		aliceCharacter.ChildRemoved:Connect(function(child)
			if child.Name == aliceArmObjectName or child.Name == phase2ObjectName then
				scheduleRunSpeedUpdate()
			end
		end)
	)

	table.insert(
		entityConnections,
		aliceCharacter.DescendantAdded:Connect(function(descendant)
			if descendant.Name == aliceArmObjectName or descendant.Name == phase2ObjectName then
				scheduleRunSpeedUpdate()
			end
		end)
	)

	table.insert(
		entityConnections,
		aliceCharacter.DescendantRemoving:Connect(function(descendant)
			if descendant.Name == aliceArmObjectName or descendant.Name == phase2ObjectName then
				scheduleRunSpeedUpdate()
			end
		end)
	)

	table.insert(
		entityConnections,
		aliceCharacter.AttributeChanged:Connect(function(attributeName)
			if attributeName == aliceArmObjectName or attributeName == phase2ObjectName then
				scheduleRunSpeedUpdate()
			end
		end)
	)
end

local function watchStudentAttributeTarget(studentCharacter, targetInstance, entityConnections)
	if not targetInstance then
		return
	end

	table.insert(
		entityConnections,
		targetInstance:GetAttributeChangedSignal(runSpeedPropertyName):Connect(function()
			if onlyLocalPlayerStudent and localPlayer and studentCharacter.Name ~= localPlayer.Name then
				return
			end

			if targetInstance:GetAttribute(runSpeedPropertyName) ~= nil then
				setAttributeIfDifferent(targetInstance, runSpeedPropertyName, currentTargetRunSpeed)
			end
		end)
	)
end

local function watchStudentValueObject(studentCharacter, valueObject, entityConnections)
	if not valueObject then
		return
	end

	if not (valueObject:IsA("NumberValue") or valueObject:IsA("IntValue")) then
		return
	end

	if valueObject.Name ~= runSpeedPropertyName then
		return
	end

	table.insert(
		entityConnections,
		valueObject:GetPropertyChangedSignal("Value"):Connect(function()
			if onlyLocalPlayerStudent and localPlayer and studentCharacter.Name ~= localPlayer.Name then
				return
			end

			setValueObjectIfDifferent(valueObject, currentTargetRunSpeed)
		end)
	)
end

local function unwatchStudentCharacter(studentCharacter)
	local existingConnections = studentEntityConnections[studentCharacter]
	if existingConnections then
		disconnectConnectionList(existingConnections)
		studentEntityConnections[studentCharacter] = nil
	end
end

local function watchStudentCharacter(studentCharacter)
	if not studentCharacter or studentEntityConnections[studentCharacter] then
		return
	end

	local entityConnections = {}
	studentEntityConnections[studentCharacter] = entityConnections

	watchStudentAttributeTarget(studentCharacter, studentCharacter, entityConnections)

	local existingHumanoid = studentCharacter:FindFirstChildOfClass("Humanoid")
	if existingHumanoid then
		watchStudentAttributeTarget(studentCharacter, existingHumanoid, entityConnections)
	end

	for _, descendant in ipairs(studentCharacter:GetDescendants()) do
		watchStudentValueObject(studentCharacter, descendant, entityConnections)
		if descendant:GetAttribute(runSpeedPropertyName) ~= nil then
			watchStudentAttributeTarget(studentCharacter, descendant, entityConnections)
		end
	end

	table.insert(
		entityConnections,
		studentCharacter.DescendantAdded:Connect(function(descendant)
			if descendant:IsA("Humanoid") then
				watchStudentAttributeTarget(studentCharacter, descendant, entityConnections)
				applyRunSpeedToStudent(studentCharacter, currentTargetRunSpeed)
				return
			end

			if (descendant:IsA("NumberValue") or descendant:IsA("IntValue")) and descendant.Name == runSpeedPropertyName then
				watchStudentValueObject(studentCharacter, descendant, entityConnections)
				setValueObjectIfDifferent(descendant, currentTargetRunSpeed)
				return
			end

			if descendant:GetAttribute(runSpeedPropertyName) ~= nil then
				watchStudentAttributeTarget(studentCharacter, descendant, entityConnections)
				setAttributeIfDifferent(descendant, runSpeedPropertyName, currentTargetRunSpeed)
			end
		end)
	)

	applyRunSpeedToStudent(studentCharacter, currentTargetRunSpeed)
end

local function bindAlicesFolder(alicesFolder)
	disconnectConnectionList(alicesFolderConnections)
	disconnectEntityMap(aliceEntityConnections)
	currentAlicesFolder = alicesFolder

	if not alicesFolder then
		scheduleRunSpeedUpdate()
		return
	end

	for _, aliceCharacter in ipairs(alicesFolder:GetChildren()) do
		watchAliceCharacter(aliceCharacter)
	end

	table.insert(
		alicesFolderConnections,
		alicesFolder.ChildAdded:Connect(function(child)
			watchAliceCharacter(child)
			scheduleRunSpeedUpdate()
		end)
	)

	table.insert(
		alicesFolderConnections,
		alicesFolder.ChildRemoved:Connect(function(child)
			unwatchAliceCharacter(child)
			scheduleRunSpeedUpdate()
		end)
	)

	table.insert(
		alicesFolderConnections,
		alicesFolder.AncestryChanged:Connect(function(_, parent)
			if parent == nil and currentAlicesFolder == alicesFolder then
				disconnectConnectionList(alicesFolderConnections)
				disconnectEntityMap(aliceEntityConnections)
				currentAlicesFolder = nil
				scheduleRunSpeedUpdate()
			end
		end)
	)

	scheduleRunSpeedUpdate()
end

local function bindStudentsFolder(studentsFolder)
	disconnectConnectionList(studentsFolderConnections)
	disconnectEntityMap(studentEntityConnections)
	currentStudentsFolder = studentsFolder

	if not studentsFolder then
		return
	end

	currentTargetRunSpeed = determineTargetRunSpeed()

	for _, studentCharacter in ipairs(studentsFolder:GetChildren()) do
		watchStudentCharacter(studentCharacter)
	end

	table.insert(
		studentsFolderConnections,
		studentsFolder.ChildAdded:Connect(function(child)
			watchStudentCharacter(child)
			scheduleRunSpeedUpdate()
		end)
	)

	table.insert(
		studentsFolderConnections,
		studentsFolder.ChildRemoved:Connect(function(child)
			unwatchStudentCharacter(child)
		end)
	)

	table.insert(
		studentsFolderConnections,
		studentsFolder.AncestryChanged:Connect(function(_, parent)
			if parent == nil and currentStudentsFolder == studentsFolder then
				disconnectConnectionList(studentsFolderConnections)
				disconnectEntityMap(studentEntityConnections)
				currentStudentsFolder = nil
			end
		end)
	)
end

local function initializeAliceRunSpeedController()
	if type(sharedEnvironment[cleanupKey]) == "function" then
		pcall(sharedEnvironment[cleanupKey])
	end

	sharedEnvironment[cleanupKey] = cleanupScript

	local existingAlicesFolder = workspace:FindFirstChild(alicesFolderName)
	if existingAlicesFolder then
		bindAlicesFolder(existingAlicesFolder)
	end

	local existingStudentsFolder = workspace:FindFirstChild(studentsFolderName)
	if existingStudentsFolder then
		bindStudentsFolder(existingStudentsFolder)
	end

	table.insert(
		globalConnections,
		workspace.ChildAdded:Connect(function(child)
			if child.Name == alicesFolderName then
				bindAlicesFolder(child)
			elseif child.Name == studentsFolderName then
				bindStudentsFolder(child)
			end
		end)
	)

	table.insert(
		globalConnections,
		workspace.ChildRemoved:Connect(function(child)
			if child == currentAlicesFolder then
				bindAlicesFolder(nil)
			elseif child == currentStudentsFolder then
				bindStudentsFolder(nil)
			end
		end)
	)

	updateAllStudentRunSpeeds()
end

initializeAliceRunSpeedController()