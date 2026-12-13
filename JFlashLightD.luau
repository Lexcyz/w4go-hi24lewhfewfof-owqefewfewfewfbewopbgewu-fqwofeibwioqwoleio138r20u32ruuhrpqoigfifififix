local replicatedFirst = game:GetService("ReplicatedFirst")
local replicatedStorage = game:GetService("ReplicatedStorage")
local playersService = game:GetService("Players")
local localPlayer = playersService.LocalPlayer

local clientModulesFolder = replicatedFirst:WaitForChild("ClientModules")
local characterCoreFolder = clientModulesFolder:WaitForChild("CharacterCore")
local toolsFolder = characterCoreFolder:WaitForChild("Tools")
local flashlightModuleScript = toolsFolder:WaitForChild("Flashlight")
local flashlightModule = require(flashlightModuleScript)

local Janitor = require(replicatedStorage.Shared.Janitor)
local flashlightNetworkEvent = require(replicatedStorage.Network.Events).Misc.Flashlight:Client()

local targetToggleDelay = 0
local targetAnimDelay = 0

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
idleAnimation.AnimationId = "rbxassetid://" .. tostring(123965379132461)
idleAnimation.Parent = flashlightModuleScript

local idleRunAnimation = Instance.new("Animation")
idleRunAnimation.AnimationId = "rbxassetid://" .. tostring(105841105035062)
idleRunAnimation.Parent = flashlightModuleScript

local equipAnimation = Instance.new("Animation")
equipAnimation.AnimationId = "rbxassetid://" .. tostring(140487295866891)
equipAnimation.Parent = flashlightModuleScript

local toggleAnimation = Instance.new("Animation")
toggleAnimation.AnimationId = "rbxassetid://" .. tostring(111131658547840)
toggleAnimation.Parent = flashlightModuleScript

local getConstantsFunc = (type(debug) == "table" and debug.getconstants) or getconstants
local setConstantFunc = (type(debug) == "table" and debug.setconstant) or setconstant

local function unlockTable(targetTable)
	if type(targetTable) == "table" and type(setreadonly) == "function" then
		setreadonly(targetTable, false)
	end
end

local function updateFlashlightAnimation(tool, character, humanoid, idleAnim, idleRunAnim, walkSpeed)
	if tool.Parent ~= character then
		return
	end

	if walkSpeed >= 18 and 0 < humanoid.MoveDirection.Magnitude then
		if idleAnim.IsPlaying then
			idleAnim:Stop(targetAnimDelay)
		end

		if idleRunAnim.IsPlaying then
			return
		end

		idleRunAnim:Play(targetAnimDelay)

		return
	end

	if idleRunAnim.IsPlaying then
		idleRunAnim:Stop(targetAnimDelay)
	end

	if not idleAnim.IsPlaying then
		idleAnim:Play(targetAnimDelay)
	end
end

local function patchSignalConstant(signal, originalValue, newValue)
	if type(getconnections) ~= "function" then
		return
	end

	if type(getConstantsFunc) ~= "function" or type(setConstantFunc) ~= "function" then
		return
	end

	local connections = getconnections(signal)
	for _, connection in ipairs(connections) do
		local callback = connection.Function
		if type(callback) == "function" then
			local success, constants = pcall(getConstantsFunc, callback)
			if success and type(constants) == "table" then
				for constantIndex, constantValue in pairs(constants) do
					if type(constantValue) == "number" and math.abs(constantValue - originalValue) < 0.0001 then
						pcall(setConstantFunc, callback, constantIndex, newValue)
					end
				end
			end
		end
	end
end

local function patchExistingFlashlightTools()
	if type(flashlightModule.Tools) == "table" then
		for _, toolEntry in ipairs(flashlightModule.Tools) do
			if type(toolEntry) == "table" then
				if toolEntry.Tool then
					patchSignalConstant(toolEntry.Tool.Activated, 0.1, targetToggleDelay)
				end

				if toolEntry.ToggleAnim then
					patchSignalConstant(toolEntry.ToggleAnim.KeyframeReached, 1, targetAnimDelay)
				end

				if toolEntry.EquipAnim and toolEntry.EquipAnim.IsPlaying and targetAnimDelay <= 0 then
					toolEntry.EquipAnim:Stop(0)
				end
			end
		end
	end

	if localPlayer then
		local playerGui = localPlayer:FindFirstChild("PlayerGui")
		local gameUI = playerGui and playerGui:FindFirstChild("GameUI")
		local mobileGui = gameUI and gameUI:FindFirstChild("Mobile")
		local hitButton = mobileGui and mobileGui:FindFirstChild("Hit")
		if hitButton then
			patchSignalConstant(hitButton.Activated, 0.1, targetToggleDelay)
		end
	end
end

unlockTable(flashlightModule)

function flashlightModule.init(tool, character, player)
	if tool and character then
		local humanoid = character:FindFirstChildOfClass("Humanoid")

		if not humanoid then
			return
		end

		if humanoid and humanoid:GetAttribute("Died") == true then
			return
		end

		character:FindFirstChild("Head")

		local animator = humanoid:FindFirstChildOfClass("Animator")
		local isFlashlightOn = false
		local toolJanitor = Janitor.new()
		local toolState = {
			Destroying = false,
			Equipped = false,
			Tool = tool,
		}

		toolState.IdleAnim = animator:LoadAnimation(idleAnimation)
		toolState.IdleRunAnim = animator:LoadAnimation(idleRunAnimation)
		toolState.EquipAnim = animator:LoadAnimation(equipAnimation)
		toolState.ToggleAnim = animator:LoadAnimation(toggleAnimation)
		toolState.Janitor = toolJanitor

		table.insert(flashlightModule.Tools, toolState)

		local hitButton = player.PlayerGui.GameUI.Mobile.Hit
		local lastToggleTime = 0

		local function canToggleFlashlight()
			local serverTimeNow = workspace:GetServerTimeNow()

			if serverTimeNow - lastToggleTime < targetToggleDelay or character:HasTag("GettingMauled") then
				return false
			end

			if tool.Parent ~= character then
				return
			end

			lastToggleTime = serverTimeNow

			return true
		end

		local function toggleFlashlight(skipAnimation)
			isFlashlightOn = not isFlashlightOn
			flashlightNetworkEvent:Fire(tool, isFlashlightOn)

			if skipAnimation then
				return
			end

			toolJanitor:Remove("Toggle")
			toolState.ToggleAnim:Play(targetAnimDelay)

			toolJanitor:Add(
				toolState.ToggleAnim.KeyframeReached:Connect(function()
					toolState.ToggleAnim:Stop(targetAnimDelay)
					toolJanitor:Remove("Toggle")
				end),
				"Disconnect",
				"Toggle"
			)
		end

		local function onMobileGuiVisibilityChanged()
			if player.PlayerGui.GameUI.Mobile.Visible then
				toolJanitor:Add(
					hitButton.Activated:Connect(function()
						if not canToggleFlashlight() then
							return
						end

						toggleFlashlight()
					end),
					"Disconnect",
					"Activated"
				)
				return
			end

			toolJanitor:Add(
				tool.Activated:Connect(function()
					if not canToggleFlashlight() then
						return
					end

					toggleFlashlight()
				end),
				"Disconnect",
				"Activated"
			)
		end

		function toolState.EquippedFunc()
			if not toolState.Destroying and not toolState.Equipped then
				toolState.Equipped = true
				toolState.EquipAnim:Play(targetAnimDelay)

				hitButton.Visible = true

				if not isFlashlightOn then
					isFlashlightOn = not isFlashlightOn
					flashlightNetworkEvent:Fire(tool, isFlashlightOn)
				end

				onMobileGuiVisibilityChanged()
				toolJanitor:Add(tool.Unequipped:Connect(toolState.UnEquipped), "Disconnect", "Unequip")

				toolJanitor:Remove("EquipDelay")
				if targetAnimDelay <= 0 then
					toolState.EquipAnim:Stop(0)
					updateFlashlightAnimation(
						tool,
						character,
						humanoid,
						toolState.IdleAnim,
						toolState.IdleRunAnim,
						humanoid.WalkSpeed
					)
				else
					toolJanitor:Add(
						task.delay(targetAnimDelay, function()
							updateFlashlightAnimation(
								tool,
								character,
								humanoid,
								toolState.IdleAnim,
								toolState.IdleRunAnim,
								humanoid.WalkSpeed
							)
							toolJanitor:Remove("EquipDelay")
						end),
						true,
						"EquipDelay"
					)
				end
			end
		end

		function toolState.UnEquipped()
			if not toolState.Destroying and toolState.Equipped then
				toolJanitor:RemoveList("EquipDelay", "Unequip", "Activated", "Toggle")
				toolState.IdleAnim:Stop(targetAnimDelay)
				toolState.IdleRunAnim:Stop(targetAnimDelay)
				toolState.EquipAnim:Stop(targetAnimDelay)
				toolState.ToggleAnim:Stop(targetAnimDelay)

				toolState.Equipped = false
				task.defer(function()
					local currentTool = character and character:FindFirstChildOfClass("Tool")

					if not currentTool or (currentTool and not table.find(keepHitButtonTools, currentTool.Name)) then
						hitButton.Visible = false
					end
				end)
			end
		end

		function toolState.Destroy()
			if toolState.Destroying then
				return
			end

			toolState.Destroying = true
			toolJanitor:Destroy()

			local toolIndex = table.find(flashlightModule.Tools, toolState)

			if toolIndex then
				table.remove(flashlightModule.Tools, toolIndex)
			end

			if toolState.IdleAnim then
				toolState.IdleAnim:Stop(0)
				toolState.IdleAnim:Destroy()
			end

			if toolState.IdleRunAnim then
				toolState.IdleRunAnim:Stop(0)
				toolState.IdleRunAnim:Destroy()
			end

			if toolState.EquipAnim then
				toolState.EquipAnim:Stop(0)
				toolState.EquipAnim:Destroy()
			end

			if toolState.ToggleAnim then
				toolState.ToggleAnim:Stop(0)
				toolState.ToggleAnim:Destroy()
			end

			if toolState.Equipped then
				task.defer(function()
					local currentTool = character and character:FindFirstChildOfClass("Tool")

					if not currentTool or (currentTool and not table.find(keepHitButtonTools, currentTool.Name)) then
						hitButton.Visible = false
					end
				end)
			end

			table.clear(toolState)

			toolState = nil
		end

		toolJanitor:Add(tool.Equipped:Connect(toolState.EquippedFunc), "Disconnect", "Equip")
		toolJanitor:Add(
			player.PlayerGui.GameUI.Mobile:GetPropertyChangedSignal("Visible"):Connect(onMobileGuiVisibilityChanged),
			"Disconnect"
		)
		onMobileGuiVisibilityChanged()

		toolJanitor:Add(
			humanoid:GetPropertyChangedSignal("WalkSpeed"):Connect(function()
				updateFlashlightAnimation(
					tool,
					character,
					humanoid,
					toolState.IdleAnim,
					toolState.IdleRunAnim,
					humanoid.WalkSpeed
				)
			end),
			"Disconnect"
		)

		toolJanitor:Add(
			humanoid:GetPropertyChangedSignal("MoveDirection"):Connect(function()
				updateFlashlightAnimation(
					tool,
					character,
					humanoid,
					toolState.IdleAnim,
					toolState.IdleRunAnim,
					humanoid.WalkSpeed
				)
			end),
			"Disconnect"
		)

		updateFlashlightAnimation(
			tool,
			character,
			humanoid,
			toolState.IdleAnim,
			toolState.IdleRunAnim,
			humanoid.WalkSpeed
		)

		return toolState
	end
end

patchExistingFlashlightTools()