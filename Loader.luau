local BASE_URL = "https://raw.githubusercontent.com/Lexcyz/z3ez13uype9281eh8whze1iehdiqhw83hepi31iheiqwheqehqwieziejzqwez921e812y108ey199190120291wuwhojlkm/main/"

local SCRIPT_FILES = {
    "JCircleJump.luau",
    "JEasyMouseClick.luau",
    "JFlashLightD.luau",
    "JFloatBlock.luau",
    "JHealPotionDelay.luau",
    "JIceCreamD.luau",
    "JInfStamina.lua",
    "JInfStv2.luau",
    "JInfTeacher1.luau",
    "JInfoTeacher.luau",
    "JItemScroll.luau",
    "JLocker ThunderRecode.luau",
    "JLockersInfo ThunderClient.luau",
    "JMeshLocker.luau",
    "JNoJumpDelay.luau",
    "JShadowVisual.luau",
    "JSpeedChange.luau",
    "JTeacherVisual.luau",
    "JVisualM.luau",
    "JinfTeacher.luau",
    "Jscroll item.luau",
}

local function loadAndRunScript(fileName: string)
    local encodedFileName = string.gsub(fileName, " ", "%%20")
    local fullUrl = BASE_URL .. encodedFileName

    local fetchSuccess, sourceCode = pcall(function()
        return game:HttpGet(fullUrl)
    end)

    if not fetchSuccess or type(sourceCode) ~= "string" then
        warn("[Loader] ดึงไฟล์ไม่สำเร็จ: " .. fileName)
        return
    end

    if sourceCode == "" then
        return
    end

    local compiledFunc, compileError = loadstring(sourceCode)
    if not compiledFunc then
        warn("[Loader] โค้ดมีปัญหาในไฟล์ " .. fileName .. ": " .. tostring(compileError))
        return
    end

    local runSuccess, runError = pcall(compiledFunc)
    if not runSuccess then
        warn("[Loader] รันไฟล์ผิดพลาด " .. fileName .. ": " .. tostring(runError))
    end
end

local function startAllScripts()
    for _, fileName in ipairs(SCRIPT_FILES) do
        task.spawn(function()
            loadAndRunScript(fileName)
        end)
    end
end

startAllScripts()
