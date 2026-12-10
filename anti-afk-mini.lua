-- ════════════════════════════════════════════════════════════════
--   防挂机 · 精简版 + 实时面板
--   加载：loadstring(game:HttpGet("https://你的地址/anti-afk-mini.lua"))()
--
--   面板显示：状态 / FPS / 延迟 / 在线人数 / 运行时长 / 内存 / 触发次数
--   按钮：暂停 / 继续 / 关闭
-- ════════════════════════════════════════════════════════════════

local Players = game:GetService("Players")
local VirtualUser = game:GetService("VirtualUser")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local lp = Players.LocalPlayer

local StatsService
pcall(function()
    StatsService = game:GetService("Stats")
end)

-- 这些是执行器环境才有的，取不到就用默认值
local PH = getgenv and getgenv() or _G
PH.__antiAfkApp = PH.__antiAfkApp or { enabled = true, alive = true, trigged = 0, fps = 0, frames = 0, start = os.clock() }

local APP = PH.__antiAfkApp
APP.enabled = true
APP.alive = true
APP.trigged = APP.trigged or 0
APP.frames = 0
APP.fps = 0
APP.start = os.clock()

-- 如果注入器支持，先禁用自带的空闲检测
if getconnections then
    for _, c in ipairs(getconnections(lp.Idled)) do
        pcall(function() c:Disable() end)
    end
end

-- 空闲时模拟点击，防止被踢
local idleConnection = lp.Idled:Connect(function()
    if not APP.enabled then
        return
    end
    VirtualUser:CaptureController()
    VirtualUser:ClickButton2(Vector2.new(0, 0))
    APP.trigged = APP.trigged + 1
end)

print("防挂机已开启")

-- ════════════════════════════════════════════════════════════════
--  面板
-- ════════════════════════════════════════════════════════════════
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
    return lp:WaitForChild("PlayerGui", 5)
end

local function formatUptime(seconds)
    seconds = math.max(0, math.floor(seconds))
    local h = math.floor(seconds / 3600)
    local m = math.floor((seconds % 3600) / 60)
    local s = seconds % 60
    if h > 0 then
        return string.format("%dh%02dm", h, m)
    end
    return string.format("%02d:%02d", m, s)
end

local function qualityColor(value, good, okay)
    if value >= good then
        return Color3.fromRGB(110, 220, 120)
    elseif value >= okay then
        return Color3.fromRGB(245, 205, 90)
    end
    return Color3.fromRGB(245, 100, 100)
end

local function getPing()
    if StatsService then
        local ok, value = pcall(function()
            return StatsService.Network.ServerStatsItem["Data Ping"]:GetValue()
        end)
        if ok and type(value) == "number" then
            return value
        end
    end
    local ok, value = pcall(function()
        return lp:GetNetworkPing() * 1000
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

local function createGui()
    local parent = getGuiParent()
    if not parent then
        return nil
    end

    local MUTED = Color3.fromRGB(150, 150, 158)
    local WHITE = Color3.fromRGB(235, 235, 235)
    local COLOR_WHITE = WHITE

    local gui = Instance.new("ScreenGui")
    gui.Name = "AntiAFKPanel"
    gui.ResetOnSpawn = false
    gui.IgnoreGuiInset = true
    gui.DisplayOrder = 999
    gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    gui.Parent = parent

    local frame = Instance.new("Frame")
    frame.Name = "Panel"
    frame.Size = UDim2.fromOffset(168, 152)
    frame.Position = UDim2.fromOffset(16, 70)
    frame.BackgroundColor3 = Color3.fromRGB(28, 28, 32)
    frame.BackgroundTransparency = 0.05
    frame.BorderSizePixel = 0
    frame.Active = true
    frame.Parent = gui

    Instance.new("UICorner", frame).CornerRadius = UDim.new(0, 8)
    local stroke = Instance.new("UIStroke")
    stroke.Color = Color3.fromRGB(72, 72, 82)
    stroke.Transparency = 0.25
    stroke.Parent = frame

    local function label(pos, size, text, textSize, bold, right, color)
        local l = Instance.new("TextLabel")
        l.BackgroundTransparency = 1
        l.Position = pos
        l.Size = size
        l.Font = bold and Enum.Font.GothamBold or Enum.Font.Gotham
        l.TextSize = textSize
        l.TextColor3 = color or COLOR_WHITE
        l.TextXAlignment = right and Enum.TextXAlignment.Right or Enum.TextXAlignment.Left
        l.Text = text
        l.Parent = frame
        return l
    end

    label(UDim2.fromOffset(8, 7), UDim2.new(1, -16, 0, 16),
        "防挂机 · 实时面板", 12, true, false, Color3.fromRGB(245, 245, 245))
    local statusLabel = label(UDim2.fromOffset(8, 24), UDim2.new(1, -16, 0, 12),
        "● 运行中", 9, false, false, Color3.fromRGB(110, 220, 120))

    local divider = Instance.new("Frame")
    divider.BackgroundColor3 = Color3.fromRGB(60, 60, 68)
    divider.BorderSizePixel = 0
    divider.Position = UDim2.fromOffset(8, 39)
    divider.Size = UDim2.fromOffset(152, 1)
    divider.Parent = frame

    local stats = {}
    local function row(y, nx, vx, vw, name, value)
        label(UDim2.fromOffset(nx, y), UDim2.fromOffset(30, 14), name, 10, false, false, MUTED)
        stats[name] = label(UDim2.fromOffset(vx, y), UDim2.fromOffset(vw, 14), value, 10, true, true, WHITE)
    end

    row(44, 8, 40, 34, "FPS", "0")
    row(44, 88, 118, 42, "延迟", "--")
    row(60, 8, 40, 34, "在线", "0")
    row(60, 88, 118, 42, "运行", "00:00")
    row(76, 8, 40, 34, "内存", "--")
    row(76, 88, 118, 42, "触发", "0")

    local function button(x, y, w, h, text)
        local b = Instance.new("TextButton")
        b.Position = UDim2.fromOffset(x, y)
        b.Size = UDim2.fromOffset(w, h)
        b.BackgroundColor3 = Color3.fromRGB(52, 52, 58)
        b.BorderSizePixel = 0
        b.Font = Enum.Font.Gotham
        b.TextSize = 11
        b.TextColor3 = WHITE
        b.Text = text
        b.Parent = frame
        Instance.new("UICorner", b).CornerRadius = UDim.new(0, 5)
        return b
    end

    local toggleBtn = button(8, 96, 152, 24, "暂停")
    local closeBtn = button(8, 124, 152, 22, "关闭面板")

    local function refresh()
        if APP.enabled then
            statusLabel.Text = "● 运行中 · Idled 保护开"
            statusLabel.TextColor3 = Color3.fromRGB(110, 220, 120)
            toggleBtn.Text = "暂停"
        else
            statusLabel.Text = "已暂停"
            statusLabel.TextColor3 = Color3.fromRGB(200, 200, 200)
            toggleBtn.Text = "继续"
        end
    end

    local function refreshStats()
        stats["FPS"].Text = tostring(math.floor(APP.fps + 0.5))
        stats["FPS"].TextColor3 = qualityColor(APP.fps, 50, 30)

        local ping = getPing()
        if ping then
            stats["延迟"].Text = string.format("%dms", ping)
            stats["延迟"].TextColor3 = qualityColor(200 - math.min(ping, 200), 120, 50)
        else
            stats["延迟"].Text = "--"
            stats["延迟"].TextColor3 = MUTED
        end

        local ok, list = pcall(function()
            return Players:GetPlayers()
        end)
        stats["在线"].Text = (ok and list) and tostring(#list) or "--"
        stats["运行"].Text = formatUptime(os.clock() - APP.start)
        local mem = getMemory()
        stats["内存"].Text = mem and string.format("%dMB", mem) or "--"
        stats["触发"].Text = tostring(APP.trigged)
    end

    toggleBtn.MouseButton1Click:Connect(function()
        APP.enabled = not APP.enabled
        refresh()
    end)

    closeBtn.MouseButton1Click:Connect(function()
        APP.alive = false
        if idleConnection then
            idleConnection:Disconnect()
            idleConnection = nil
        end
        gui:Destroy()
    end)

    -- 拖动
    local dragging, dragInput, dragStart, startPos
    frame.InputBegan:Connect(function(input)
        local t = input.UserInputType
        if t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch then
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
        local t = input.UserInputType
        if t == Enum.UserInputType.MouseMovement or t == Enum.UserInputType.Touch then
            dragInput = input
        end
    end)
    UserInputService.InputChanged:Connect(function(input)
        if input == dragInput and dragging and dragStart then
            local delta = input.Position - dragStart
            frame.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
        end
    end)

    refresh()
    refreshStats()
    return { refresh = refresh, refreshStats = refreshStats }
end

local panel
pcall(function()
    panel = createGui()
end)

-- 帧计数 → FPS
pcall(function()
    RunService.RenderStepped:Connect(function()
        APP.frames = APP.frames + 1
    end)
end)

-- 每秒刷新
task.spawn(function()
    while APP.alive do
        task.wait(1)
        if not APP.alive then
            break
        end
        APP.fps = APP.frames
        APP.frames = 0
        if panel then
            pcall(panel.refreshStats)
        end
    end
end)

task.spawn(function()
    while APP.alive do
        task.wait(1)
        if not APP.alive then
            break
        end
        if panel then
            pcall(panel.refresh)
        end
    end
end)
