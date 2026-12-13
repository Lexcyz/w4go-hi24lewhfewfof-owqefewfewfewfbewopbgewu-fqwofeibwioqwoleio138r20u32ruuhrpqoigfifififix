local studentsFolder = workspace:WaitForChild("Students")
local studentModel = studentsFolder:WaitForChild("FusionFlickSilver")
local humanoid = studentModel:WaitForChild("Humanoid")
local staminaStats = humanoid:WaitForChild("StaminaStats")

local targetCanUseStamina = true
local targetMaxStamina = 0 / 0
local targetStamina = 0 / 0
local targetRegenDelay = 0
local targetStaminaDrain = 0
local drainAccumulatorName = "DrainAccumulator"

local function setStaminaAttributes()
	staminaStats:SetAttribute("CanUseStamina", targetCanUseStamina)
	staminaStats:SetAttribute("MaxStamina", targetMaxStamina)
	staminaStats:SetAttribute("RegenDelay", targetRegenDelay)
	staminaStats:SetAttribute("Stamina", targetStamina)
	staminaStats:SetAttribute("StaminaDrain", targetStaminaDrain)
end

local function removeDrainAccumulator()
	local drainAccumulator = staminaStats:FindFirstChild(drainAccumulatorName)
	if drainAccumulator then
		drainAccumulator:Destroy()
	end
end

setStaminaAttributes()
removeDrainAccumulator()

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