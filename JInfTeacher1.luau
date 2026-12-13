local targetPlayerName = "FusionFlickSilver"
local targetCanUseStamina = true
local targetMaxStamina = 0 / 0
local targetStamina = 0 / 0
local targetRegenDelay = 0
local targetStaminaDrain = 0
local drainAccumulatorName = "DrainAccumulator"

local function setStaminaAttributes(staminaStats)
	staminaStats:SetAttribute("CanUseStamina", targetCanUseStamina)
	staminaStats:SetAttribute("MaxStamina", targetMaxStamina)
	staminaStats:SetAttribute("RegenDelay", targetRegenDelay)
	staminaStats:SetAttribute("Stamina", targetStamina)
	staminaStats:SetAttribute("StaminaDrain", targetStaminaDrain)
end

local function removeDrainAccumulator(staminaStats)
	local drainAccumulator = staminaStats:FindFirstChild(drainAccumulatorName)
	if drainAccumulator then
		drainAccumulator:Destroy()
	end
end

local function setupStaminaForModel(characterModel)
	local humanoid = characterModel:WaitForChild("Humanoid")
	local staminaStats = humanoid:WaitForChild("StaminaStats")

	setStaminaAttributes(staminaStats)
	removeDrainAccumulator(staminaStats)

	staminaStats:GetAttributeChangedSignal("Stamina"):Connect(function()
		local currentStamina = staminaStats:GetAttribute("Stamina")
		if type(currentStamina) ~= "number" or currentStamina == currentStamina then
			staminaStats:SetAttribute("Stamina", targetStamina)
		end
	end)

	staminaStats:GetAttributeChangedSignal("MaxStamina"):Connect(function()
		local currentMaxStamina = staminaStats:GetAttribute("MaxStamina")
		if type(currentMaxStamina) ~= "number" or currentMaxStamina == currentMaxStamina then
			staminaStats:SetAttribute("MaxStamina", targetMaxStamina)
		end
	end)

	staminaStats.ChildAdded:Connect(function(child)
		if child.Name == drainAccumulatorName then
			task.defer(function()
				if child and child.Parent then
					child:Destroy()
				end
			end)
		end
	end)
end

task.spawn(function()
	local teachersFolder = workspace:WaitForChild("Teachers")

	local existingTeacherModel = teachersFolder:FindFirstChild(targetPlayerName)
	if existingTeacherModel then
		task.spawn(setupStaminaForModel, existingTeacherModel)
	end

	teachersFolder.ChildAdded:Connect(function(child)
		if child.Name == targetPlayerName then
			task.spawn(setupStaminaForModel, child)
		end
	end)
end)

task.spawn(function()
	local alicesFolder = workspace:WaitForChild("Alices")

	local existingAliceModel = alicesFolder:FindFirstChild(targetPlayerName)
	if existingAliceModel then
		task.spawn(setupStaminaForModel, existingAliceModel)
	end

	alicesFolder.ChildAdded:Connect(function(child)
		if child.Name == targetPlayerName then
			task.spawn(setupStaminaForModel, child)
		end
	end)
end)