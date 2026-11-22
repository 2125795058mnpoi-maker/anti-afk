--[[
    ════════════════════════════════════════════════════════════════
      Roblox 防挂机 v2 · 实时状态面板
    ════════════════════════════════════════════════════════════════
    功能
      1. 20 分钟无操作断线保护（Player.Idled 触发时补一次输入）
      2. 每 5 分钟在屏幕中间附近「点一下屏幕」，保持游戏内活跃
         （想换成原地跳：把 CONFIG.action 改成 "jump"）
      3. 实时面板：FPS / 延迟 / 在线人数 / 运行时长 / 内存 / 点击次数
      4. 面板可拖动：暂停、开关自动点击、关闭脚本

    加载方式（换成脚本实际地址）
      loadstring(game:HttpGet("https://你的地址/anti-afk.lua"))()

    风险提示
      · 第三方执行器 / 自动化工具违反 Roblox 用户协议，可能封号；
      · 本脚本只模拟本地输入，不读取、不修改任何游戏数据；
      · 建议先用备用账号测试，风险自担。
    ════════════════════════════════════════════════════════════════
]]

------------------------------------------------------------------------
-- 设置（需要的话改这里）
------------------------------------------------------------------------
local CONFIG = {
    -- 断线保护
    idleHandler       = true,   -- 拦截 20 分钟无操作断线（建议开）
    keepAlive         = false,  -- 额外心跳，一般用不到
    keepAliveInterval = 240,    -- 心跳间隔（秒）

    -- 定时动作：click = 点屏幕，jump = 原地跳，none = 不做
    action            = "click",
    actionInterval    = 300,    -- 动作间隔（秒）
    clickButton       = 1,      -- 1 = 左键，2 = 右键（右键更不容易误触游戏按钮）
    clickRadius       = 90,     -- 在屏幕中心这个半径内随机点（像素）

    -- 面板
    showGui           = true,
    statsInterval     = 1,      -- 面板数据刷新间隔（秒）
}

------------------------------------------------------------------------
-- 基础服务
------------------------------------------------------------------------
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local LocalPlayer = Players.LocalPlayer

-- VirtualUser / Stats 是执行器环境下才有的服务，取不到就降级
local VirtualUser
pcall(function()
    VirtualUser = game:GetService("VirtualUser")
end)

local StatsService
pcall(function()
    StatsService = game:GetService("Stats")
end)

local state = {
    alive   = true,                    -- 脚本是否存活（关闭时 false）
    enabled = true,                    -- 自动化总开关（暂停 = false）
    action  = CONFIG.action ~= "none", -- 定时动作开关
}

local clickCount = 0
local startTime = os.time()

------------------------------------------------------------------------
-- 通用小工具
------------------------------------------------------------------------
local COLOR_GREEN = Color3.fromRGB(110, 220, 120)
local COLOR_YELLOW = Color3.fromRGB(245, 205, 90)
local COLOR_RED = Color3.fromRGB(245, 100, 100)
local COLOR_WHITE = Color3.fromRGB(235, 235, 235)
local COLOR_MUTED = Color3.fromRGB(150, 150, 158)

local function formatUptime(seconds)
    seconds = math.max(0, math.floor(seconds))
    local hours = math.floor(seconds / 3600)
    local minutes = math.floor((seconds % 3600) / 60)
    local secs = seconds % 60
    if hours > 0 then
        return string.format("%dh%02dm", hours, minutes)
    end
    return string.format("%02d:%02d", minutes, secs)
end

local function qualityColor(value, good, okay)
    if value >= good then
        return COLOR_GREEN
    elseif value >= okay then
        return COLOR_YELLOW
    end
    return COLOR_RED
end

------------------------------------------------------------------------
-- 动作：模拟一次点击 / 原地跳
------------------------------------------------------------------------
local function getViewportSize()
    local camera = workspace.CurrentCamera
    if camera and camera.ViewportSize and camera.ViewportSize.X > 0 then
        return camera.ViewportSize
    end
    return Vector2.new(1280, 720)
end

local function randomClickPosition()
    local viewport = getViewportSize()
    local centerX = viewport.X / 2
    local centerY = viewport.Y / 2
    local angle = math.random() * math.pi * 2
    local distance = CONFIG.clickRadius * math.sqrt(math.random())
    local x = math.clamp(centerX + math.cos(angle) * distance, 4, viewport.X - 4)
    local y = math.clamp(centerY + math.sin(angle) * distance, 4, viewport.Y - 4)
    return Vector2.new(x, y)
end

-- 补一次右键输入（不给具体坐标，不会点到界面按钮），用于重置挂机计时
local function pulseInput()
    if not VirtualUser then
        return false
    end
    return pcall(function()
        VirtualUser:CaptureController()
        VirtualUser:ClickButton2(Vector2.new())
    end)
end

-- 在屏幕中间随机点一下
local function doClick()
    if not VirtualUser then
        return false
    end
    local position = randomClickPosition()
    local ok = pcall(function()
        VirtualUser:CaptureController()
        if CONFIG.clickButton == 2 then
            VirtualUser:ClickButton2(position)
        else
            VirtualUser:ClickButton1(position)
        end
    end)
    if ok then
        clickCount = clickCount + 1
        return true
    end
    return false
end

-- 原地跳（action = "jump" 时使用）
local function doJump()
    local character = LocalPlayer.Character
    if not character then
        return false
    end
    local humanoid = character:FindFirstChildOfClass("Humanoid")
    if not humanoid or humanoid.Health <= 0 then
        return false
    end
    return pcall(function()
        humanoid.Jump = true
    end)
end

local function doAction()
    if CONFIG.action == "click" then
        return doClick()
    elseif CONFIG.action == "jump" then
        return doJump()
    end
    return false
end

------------------------------------------------------------------------
-- FPS 统计
------------------------------------------------------------------------
local frameCount = 0
local lastFps = 0
local renderConnection
pcall(function()
    renderConnection = RunService.RenderStepped:Connect(function()
        frameCount = frameCount + 1
    end)
end)

------------------------------------------------------------------------
-- 延迟 / 内存
------------------------------------------------------------------------
local function getPing()
    -- 标准做法：Stats.Network.ServerStatsItem["Data Ping"]
    if StatsService then
        local ok, value = pcall(function()
            return StatsService.Network.ServerStatsItem["Data Ping"]:GetValue()
        end)
        if ok and type(value) == "number" then
            return value
        end
    end

    -- 备用：网络延迟（秒）+ 本地处理时间
    local ok, value = pcall(function()
        return LocalPlayer:GetNetworkPing() * 1000
    end)
    if ok and type(value) == "number" then
        return value
    end
    return nil
end

local function getMemory()
    if not StatsService then
        return nil
    end
    local ok, value = pcall(function()
        return StatsService:GetTotalMemoryUsageMb()
    end)
    if ok and type(value) == "number" then
        return value
    end
    return nil
end

------------------------------------------------------------------------
-- 1) 20 分钟无操作断线保护
------------------------------------------------------------------------
local idleConnection
if CONFIG.idleHandler then
    idleConnection = LocalPlayer.Idled:Connect(function()
        if state.enabled then
            pulseInput()
        end
    end)
end

------------------------------------------------------------------------
-- 面板
------------------------------------------------------------------------
local function getGuiParent()
    local ok, parent = pcall(function()
        return gethui and gethui() or nil
    end)
    if ok and parent then
        return parent
    end

    ok, parent = pcall(function()
        return game:GetService("CoreGui")
    end)
    if ok and parent then
        return parent
    end

    return LocalPlayer:WaitForChild("PlayerGui", 5)
end

local function createGui()
    local parent = getGuiParent()
    if not parent then
        return nil
    end

    local gui = Instance.new("ScreenGui")
    gui.Name = "AntiAFK"
    gui.ResetOnSpawn = false
    gui.IgnoreGuiInset = true
    gui.DisplayOrder = 999
    gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    gui.Parent = parent

    local frame = Instance.new("Frame")
    frame.Name = "Panel"
    frame.Size = UDim2.fromOffset(172, 158)
    frame.Position = UDim2.fromOffset(16, 70)
    frame.BackgroundColor3 = Color3.fromRGB(28, 28, 32)
    frame.BackgroundTransparency = 0.05
    frame.BorderSizePixel = 0
    frame.Active = true
    frame.Parent = gui

    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, 8)
    corner.Parent = frame

    local stroke = Instance.new("UIStroke")
    stroke.Color = Color3.fromRGB(72, 72, 82)
    stroke.Transparency = 0.25
    stroke.Parent = frame

    -- 小工具：创建文字
    local function makeLabel(position, size, text, textSize, isBold, isRightAligned, color)
        local label = Instance.new("TextLabel")
        label.BackgroundTransparency = 1
        label.Position = position
        label.Size = size
        label.Font = isBold and Enum.Font.GothamBold or Enum.Font.Gotham
        label.TextSize = textSize
        label.TextColor3 = color or COLOR_WHITE
        label.TextXAlignment = isRightAligned and Enum.TextXAlignment.Right or Enum.TextXAlignment.Left
        label.Text = text
        label.Parent = frame
        return label
    end

    -- 标题 / 状态
    makeLabel(UDim2.fromOffset(8, 7), UDim2.new(1, -16, 0, 16),
        "Roblox 防挂机 v2", 12, true, false, Color3.fromRGB(245, 245, 245))
    local statusLabel = makeLabel(UDim2.fromOffset(8, 25), UDim2.new(1, -16, 0, 12),
        "● 运行中 · 断线保护开", 9, false, false, COLOR_GREEN)

    -- 分割线
    local divider = Instance.new("Frame")
    divider.BackgroundColor3 = Color3.fromRGB(60, 60, 68)
    divider.BorderSizePixel = 0
    divider.Position = UDim2.fromOffset(8, 41)
    divider.Size = UDim2.fromOffset(156, 1)
    divider.Parent = frame

    -- 数据行
    local statLabels = {}
    local function makeStat(rowY, nameX, valueX, valueWidth, name, value)
        makeLabel(UDim2.fromOffset(nameX, rowY), UDim2.fromOffset(30, 14),
            name, 10, false, false, COLOR_MUTED)
        statLabels[name] = makeLabel(UDim2.fromOffset(valueX, rowY), UDim2.fromOffset(valueWidth, 14),
            value, 10, true, true, COLOR_WHITE)
    end

    makeStat(46, 8, 40, 36, "FPS", "0")
    makeStat(46, 88, 120, 44, "延迟", "--")
    makeStat(62, 8, 40, 36, "在线", "0")
    makeStat(62, 88, 120, 44, "运行", "00:00")
    makeStat(78, 8, 40, 36, "内存", "--")
    makeStat(78, 88, 120, 44, "点击", "0")

    -- 按钮
    local function makeButton(posX, posY, width, height, text)
        local button = Instance.new("TextButton")
        button.Position = UDim2.fromOffset(posX, posY)
        button.Size = UDim2.fromOffset(width, height)
        button.BackgroundColor3 = Color3.fromRGB(52, 52, 58)
        button.BorderSizePixel = 0
        button.AutoButtonColor = true
        button.Font = Enum.Font.Gotham
        button.TextSize = 11
        button.TextColor3 = COLOR_WHITE
        button.Text = text
        button.Parent = frame

        local buttonCorner = Instance.new("UICorner")
        buttonCorner.CornerRadius = UDim.new(0, 5)
        buttonCorner.Parent = button

        return button
    end

    local pauseButton = makeButton(8, 96, 52, 24, "暂停")
    local actionButton = makeButton(66, 96, 98, 24, "点击：开")
    local closeButton = makeButton(8, 126, 156, 22, "关闭脚本")

    local function refreshControls()
        if state.enabled then
            statusLabel.Text = "● 运行中 · 断线保护开"
            statusLabel.TextColor3 = COLOR_GREEN
            pauseButton.Text = "暂停"
        else
            statusLabel.Text = "已暂停"
            statusLabel.TextColor3 = Color3.fromRGB(200, 200, 200)
            pauseButton.Text = "继续"
        end

        local actionName = CONFIG.action == "jump" and "跳跃" or "点击"
        actionButton.Text = actionName .. "：" .. (state.action and "开" or "关")
    end

    local function updateStats()
        statLabels["FPS"].Text = tostring(math.floor(lastFps + 0.5))
        statLabels["FPS"].TextColor3 = qualityColor(lastFps, 50, 30)

        local ping = getPing()
        if ping then
            statLabels["延迟"].Text = string.format("%dms", ping)
            statLabels["延迟"].TextColor3 = qualityColor(200 - math.min(ping, 200), 120, 50)
        else
            statLabels["延迟"].Text = "--"
            statLabels["延迟"].TextColor3 = COLOR_MUTED
        end

        local ok, playerList = pcall(function()
            return Players:GetPlayers()
        end)
        statLabels["在线"].Text = (ok and playerList) and tostring(#playerList) or "--"

        statLabels["运行"].Text = formatUptime(os.time() - startTime)

        local memory = getMemory()
        statLabels["内存"].Text = memory and string.format("%dMB", memory) or "--"

        statLabels["点击"].Text = tostring(clickCount)
    end

    pauseButton.MouseButton1Click:Connect(function()
        state.enabled = not state.enabled
        refreshControls()
    end)

    actionButton.MouseButton1Click:Connect(function()
        state.action = not state.action
        refreshControls()
    end)

    closeButton.MouseButton1Click:Connect(function()
        state.alive = false
        if idleConnection then
            idleConnection:Disconnect()
            idleConnection = nil
        end
        if renderConnection then
            renderConnection:Disconnect()
            renderConnection = nil
        end
        gui:Destroy()
    end)

    -- 拖动
    local dragging, dragInput, dragStart, startPos
    local function updateDrag(input)
        local delta = input.Position - dragStart
        frame.Position = UDim2.new(
            startPos.X.Scale, startPos.X.Offset + delta.X,
            startPos.Y.Scale, startPos.Y.Offset + delta.Y
        )
    end

    frame.InputBegan:Connect(function(input)
        local inputType = input.UserInputType
        if inputType == Enum.UserInputType.MouseButton1
            or inputType == Enum.UserInputType.Touch then
            dragging = true
            dragStart = input.Position
            startPos = frame.Position

            input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End then
                    dragging = false
                end
            end)
        end
    end)

    frame.InputChanged:Connect(function(input)
        local inputType = input.UserInputType
        if inputType == Enum.UserInputType.MouseMovement
            or inputType == Enum.UserInputType.Touch then
            dragInput = input
        end
    end)

    UserInputService.InputChanged:Connect(function(input)
        if input == dragInput and dragging then
            updateDrag(input)
        end
    end)

    refreshControls()
    updateStats()

    return {
        updateStats = updateStats,
        refreshControls = refreshControls,
    }
end

local panel
if CONFIG.showGui then
    local ok, result = pcall(createGui)
    if ok then
        panel = result
    end
end

------------------------------------------------------------------------
-- 2) 定时动作循环（点屏幕 / 原地跳）
------------------------------------------------------------------------
task.spawn(function()
    while state.alive do
        task.wait(CONFIG.actionInterval * (0.85 + math.random() * 0.3))
        if not state.alive then
            break
        end
        if state.enabled and state.action then
            doAction()
        end
    end
end)

------------------------------------------------------------------------
-- 3) 额外心跳（默认关闭）
------------------------------------------------------------------------
task.spawn(function()
    while state.alive do
        task.wait(CONFIG.keepAliveInterval * (0.85 + math.random() * 0.3))
        if not state.alive then
            break
        end
        if state.enabled and state.keepAlive then
            pulseInput()
        end
    end
end)

------------------------------------------------------------------------
-- 4) 面板数据刷新循环
------------------------------------------------------------------------
task.spawn(function()
    while state.alive do
        task.wait(CONFIG.statsInterval)
        if not state.alive then
            break
        end
        lastFps = frameCount
        frameCount = 0
        if panel then
            pcall(panel.updateStats)
        end
    end
end)

------------------------------------------------------------------------
-- 启动信息
------------------------------------------------------------------------
print("[Anti-AFK] v2 已启动：断线保护 " .. (CONFIG.idleHandler and "开" or "关")
    .. "；定时动作 " .. CONFIG.action .. "；面板 " .. (panel and "开" or "关"))
if not VirtualUser then
    warn("[Anti-AFK] 当前执行器不支持 VirtualUser，断线保护 / 自动点击可能无效。")
end
