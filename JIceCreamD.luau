local replicatedFirst = game:GetService("ReplicatedFirst")
local replicatedStorage = game:GetService("ReplicatedStorage")
local playersService = game:GetService("Players")
local userInputService = game:GetService("UserInputService")
local localPlayer = playersService.LocalPlayer

local clientModulesFolder = replicatedFirst:WaitForChild("ClientModules")
local characterCoreFolder = clientModulesFolder:WaitForChild("CharacterCore")
local toolsFolder = characterCoreFolder:WaitForChild("Tools")
local oreoBarModuleScript = toolsFolder:WaitForChild("OreoBar")
local oreoBarModule = require(oreoBarModuleScript)

local Janitor = require(replicatedStorage.Shared.Janitor)
local useOreoBarEvent = require(replicatedStorage.Network.Events).Misc.UseOreoBar:Client()

require(replicatedFirst.ClientBindables)

local targetToolName = "OreoBar"
local targetEatDelay = 0
local targetAnimDelay = 0
local targetEatAnimSpeed = 1 / 3.5
local targetIdleAnimSpeed = 1
local stopEatAnimImmediately = false
local eatAnimDetectWindow = 1

local keepHitButtonTools = {
	"Bat",
	"Flashlight",
	"HealPotion",
	"OreoBar",
	"Polaroid",
	"LibraryBook",
	"Snowball",
}

local idleAnimation = Instance.new("Animation")
idleAnimation.AnimationId = "rbxassetid://" .. tostring(133484444522439)
idleAnimation.Parent = oreoBarModuleScript

local patchedTools = {}
local watchedAnimators = {}
local lastEatActionTime = 0

local function unlockTable(targetTable)
	if type(targetTable) == "table" and type(setreadonly) == "function" then
		setreadonly(targetTable, false)
	end
end

local function isActionAnimationPriority(priority)
	return priority == Enum.AnimationPriority.Action
		or priority == Enum.AnimationPriority.Action2
		or priority == Enum.AnimationPriority.Action3
		or priority == Enum.AnimationPriority.Action4
end

local function applyEatAnimationSettings(animationTrack)
	if not animationTrack then
		return
	end

	local animationObject = animationTrack.Animation
	if animationObject and animationObject.AnimationId == idleAnimation.AnimationId then
		return
	end

	if not isActionAnimationPriority(animationTrack.Priority) then
		return
	end

	local function applyNow()
		if not animationTrack or not animationTrack.IsPlaying then
			return
		end

		if stopEatAnimImmediately then
			animationTrack:Stop(0)
		else
			animationTrack:AdjustSpeed(targetEatAnimSpeed)
		end
	end

	if targetAnimDelay > 0 then
		task.delay(targetAnimDelay, applyNow)
	else
		applyNow()
	end
end

local function watchCharacterAnimator(character)
	if not character then
		return
	end

	task.spawn(function()
		local humanoid = character:WaitForChild("Humanoid", 10)
		if not humanoid then
			return
		end

		local animator = humanoid:WaitForChild("Animator", 10)
		if not animator or watchedAnimators[animator] then
			return
		end

		watchedAnimators[animator] = true

		animator.AnimationPlayed:Connect(function(animationTrack)
			local equippedOreoBar = character:FindFirstChild(targetToolName)
			if not equippedOreoBar then
				return
			end

			local timeSinceEat = workspace:GetServerTimeNow() - lastEatActionTime
			if timeSinceEat <= eatAnimDetectWindow then
				applyEatAnimationSettings(animationTrack)
			end
		end)

		animator.AncestryChanged:Connect(function(_, parent)
			if parent == nil then
				watchedAnimators[animator] = nil
			end
		end)
	end)
end

local function patchOreoBarTool(tool)
	if not tool or not tool:IsA("Tool") or tool.Name ~= targetToolName then
		return
	end

	if patchedTools[tool] then
		return
	end

	patchedTools[tool] = true

	if not tool.Enabled then
		tool.Enabled = true
	end

	if tool:GetAttribute("Using") then
		lastEatActionTime = workspace:GetServerTimeNow()
		tool:SetAttribute("Using", false)
	end

	tool:GetPropertyChangedSignal("Enabled"):Connect(function()
		if not tool.Enabled then
			tool.Enabled = true
		end
	end)

	tool:GetAttributeChangedSignal("Using"):Connect(function()
		if tool:GetAttribute("Using") then
			lastEatActionTime = workspace:GetServerTimeNow()
			tool:SetAttribute("Using", false)
		end
	end)

	tool.AncestryChanged:Connect(function(_, parent)
		if parent == nil then
			patchedTools[tool] = nil
		end
	end)
end

local function scanContainerForOreoBar(container)
	if not container then
		return
	end

	for _, child in ipairs(container:GetChildren()) do
		patchOreoBarTool(child)
	end

	container.ChildAdded:Connect(function(child)
		patchOreoBarTool(child)
	end)
end

local function setupExistingOreoBarWatcher()
	if not localPlayer then
		return
	end

	local backpack = localPlayer:FindFirstChildOfClass("Backpack")
	if backpack then
		scanContainerForOreoBar(backpack)
	end

	localPlayer.ChildAdded:Connect(function(child)
		if child:IsA("Backpack") then
			scanContainerForOreoBar(child)
		end
	end)

	if localPlayer.Character then
		scanContainerForOreoBar(localPlayer.Character)
		watchCharacterAnimator(localPlayer.Character)
	end

	localPlayer.CharacterAdded:Connect(function(character)
		scanContainerForOreoBar(character)
		watchCharacterAnimator(character)
	end)
end

unlockTable(oreoBarModule)

function oreoBarModule.init(tool, character, player)
	if tool and character then
		local humanoid = character:FindFirstChildOfClass("Humanoid")

		if not humanoid then
			return
		end

		if humanoid and humanoid:GetAttribute("Died") == true then
			return
		end

		patchOreoBarTool(tool)
		watchCharacterAnimator(character)

		local animator = humanoid:FindFirstChildOfClass("Animator")
		local toolJanitor = Janitor.new()
		local toolState = {
			Destroying = false,
			Equipped = false,
			Tool = tool,
		}
		toolState.IdleAnim = animator:LoadAnimation(idleAnimation)
		toolState.Janitor = toolJanitor

		local lastUseTime = 0

		local function canUseNow()
			if targetEatDelay <= 0 then
				return true
			end

			local serverTimeNow = workspace:GetServerTimeNow()
			if serverTimeNow - lastUseTime < targetEatDelay then
				return false
			end

			lastUseTime = serverTimeNow
			return true
		end

		local function fireUseOreoBar()
			tool.Enabled = true
			tool:SetAttribute("Using", false)
			lastEatActionTime = workspace:GetServerTimeNow()
			useOreoBarEvent:Fire(tool)
		end

		function toolState.EquippedFunc()
			if not toolState.Destroying and not toolState.Equipped then
				toolState.Equipped = true
				toolState.IdleAnim:Play(targetAnimDelay, 1, targetIdleAnimSpeed)

				local staminaStats = humanoid:WaitForChild("StaminaStats")
				toolJanitor:Add(
					player.PlayerGui.GameUI.Mobile.Hit.Activated:Connect(function()
						if character then
							if character and character:HasTag("GettingMauled") then
								return
							end

							local currentStamina = staminaStats:GetAttribute("Stamina")
							local maxStamina = staminaStats:GetAttribute("MaxStamina")

							if not (maxStamina <= currentStamina) and canUseNow() then
								fireUseOreoBar()
							end
						end
					end),
					"Disconnect",
					"Activated"
				)

				toolJanitor:Add(
					userInputService.InputBegan:Connect(function(inputObject, gameProcessedEvent)
						if character then
							if character and character:HasTag("GettingMauled") then
								return
							end

							local currentStamina = staminaStats:GetAttribute("Stamina")
							local maxStamina = staminaStats:GetAttribute("MaxStamina")

							if not (maxStamina <= currentStamina) and canUseNow() then
								if player.PlayerGui.OptionsMenu.PressKeyNotice.Visible then
									return
								end

								if inputObject.UserInputType == Enum.UserInputType.Keyboard and gameProcessedEvent then
									return
								end

								if
									inputObject.UserInputType == Enum.UserInputType.MouseButton1
									and not gameProcessedEvent
								then
									fireUseOreoBar()
									return
								end

								if inputObject.KeyCode ~= Enum.KeyCode.ButtonR2 then
									return
								end

								fireUseOreoBar()
							end
						end
					end),
					"Disconnect",
					"Activated2"
				)

				player.PlayerGui.GameUI.Mobile.Hit.Visible = true
				toolJanitor:Add(
					tool.Unequipped:Connect(function()
						if not toolState.Destroying and toolState.Equipped then
							toolJanitor:RemoveList("Unequip", "Activated", "Activated2")
							toolState.IdleAnim:Stop(targetAnimDelay)

							toolState.Equipped = false
							task.defer(function()
								local currentTool = character and character:FindFirstChildOfClass("Tool")

								if
									not currentTool
									or (currentTool and not table.find(keepHitButtonTools, currentTool.Name))
								then
									player.PlayerGui.GameUI.Mobile.Hit.Visible = false
								end
							end)
						end
					end),
					"Disconnect",
					"Unequip"
				)
			end
		end

		function toolState.Destroy()
			if toolState.Destroying then
				return
			end

			toolState.Destroying = true
			toolJanitor:Destroy()

			if toolState.IdleAnim then
				toolState.IdleAnim:Stop(0)
				toolState.IdleAnim:Destroy()
			end

			if toolState.Equipped then
				task.defer(function()
					local currentTool = character and character:FindFirstChildOfClass("Tool")

					if not currentTool or (currentTool and not table.find(keepHitButtonTools, currentTool.Name)) then
						player.PlayerGui.GameUI.Mobile.Hit.Visible = false
					end
				end)
			end

			table.clear(toolState)

			toolState = nil
		end

		toolJanitor:Add(tool.Equipped:Connect(toolState.EquippedFunc), "Disconnect", "Equip")

		return toolState
	end
end

setupExistingOreoBarWatcher()