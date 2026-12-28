--===========================================================
-- CAR MENU v3 - diagnostics + constraint-safe movement
--===========================================================

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local localPlayer = Players.LocalPlayer
local camera = Workspace.CurrentCamera
local mouse = localPlayer:GetMouse()

local MAX_POWER = 100000
local FLY_MULT = 0.1
local SPIN_MULT = 0.01

local State = {
    vehicle = nil,
    seat = nil,
    fly = false, flyPower = 100,
    myLook = false,
    noclip = false,
    spin = false, spinPower = 100,
    vFling = false, vFlingPower = 100,
    vFlingAngle = 0, vFlingBase = nil,
    clickFling = false,
    loopFling = false, loopTargets = {},
    loopCycle = 0, loopLastLaunch = 0,
    esp = false, espTargets = {},
    espHighlights = {},
    flyInput = {f=0,b=0,l=0,r=0,u=0,d=0},
    noclipOrig = {},
    anchorsOrig = {},
    savedConstraints = {},
    parts = {},          -- {[part] = offsetCFrame from primary}
    gui = nil,
    mainFrame = nil,
    miniPanel = nil,
    reopenBtn = nil,
    statusLabel = nil,
    debugLabel = nil,
    tabs = {},
    content = {},
    tabOrder = {"Fly","MyLook","Noclip","Spin","Fling","ESP","Settings"},
}

--=============== LOGGING ===============
local function log(msg)
    print("[CarMenu] " .. tostring(msg))
    if State.statusLabel then State.statusLabel.Text = tostring(msg) end
end

--=============== UTILITY ===============
local function make(class, props, parent)
    local ok, inst = pcall(Instance.new, class)
    if not ok then
        warn("[CarMenu] Instance.new failed for " .. class)
        return nil
    end
    for k, v in pairs(props) do
        pcall(function() inst[k] = v end)
    end
    if parent then inst.Parent = parent end
    return inst
end

local function makeDraggable(frame, handle)
    handle = handle or frame
    local dragging, dragStart, startPos
    handle.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
           or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            dragStart = input.Position
            startPos = frame.Position
            local conn
            conn = input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End then
                    dragging = false
                    conn:Disconnect()
                end
            end)
        end
    end)
    UserInputService.InputChanged:Connect(function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement
           or input.UserInputType == Enum.UserInputType.Touch) then
            local delta = input.Position - dragStart
            frame.Position = UDim2.new(
                startPos.X.Scale, startPos.X.Offset + delta.X,
                startPos.Y.Scale, startPos.Y.Offset + delta.Y
            )
        end
    end)
end

local function makeButton(parent, text, size, callback, color)
    local btn = make("TextButton", {
        Text = text, Size = size,
        BackgroundColor3 = color or Color3.fromRGB(45, 52, 70),
        TextColor3 = Color3.fromRGB(240, 240, 245),
        Font = Enum.Font.GothamMedium, TextSize = 15,
        AutoButtonColor = true, BorderSizePixel = 0,
    }, parent)
    if btn then
        make("UICorner", {CornerRadius = UDim.new(0, 10)}, btn)
        btn.MouseButton1Click:Connect(callback)
    end
    return btn
end

local function makeToggle(parent, label, default, callback)
    local row = make("Frame", {
        Size = UDim2.new(1, 0, 0, 50),
        BackgroundColor3 = Color3.fromRGB(38, 44, 60),
        BorderSizePixel = 0,
    }, parent)
    make("UICorner", {CornerRadius = UDim.new(0, 8)}, row)
    make("TextLabel", {
        Text = label, Size = UDim2.new(1, -80, 1, 0),
        Position = UDim2.new(0, 12, 0, 0),
        BackgroundTransparency = 1,
        TextColor3 = Color3.fromRGB(230, 230, 240),
        Font = Enum.Font.GothamMedium, TextSize = 15,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, row)
    local track = make("Frame", {
        Size = UDim2.new(0, 50, 0, 28),
        Position = UDim2.new(1, -62, 0.5, -14),
        BackgroundColor3 = Color3.fromRGB(70, 78, 100),
        BorderSizePixel = 0,
    }, row)
    make("UICorner", {CornerRadius = UDim.new(0, 14)}, track)
    local knob = make("Frame", {
        Size = UDim2.new(0, 22, 0, 22),
        Position = UDim2.new(0, 3, 0.5, -11),
        BackgroundColor3 = Color3.fromRGB(240, 240, 250),
        BorderSizePixel = 0,
    }, track)
    make("UICorner", {CornerRadius = UDim.new(0, 11)}, knob)
    local on = default or false
    local function render()
        if on then
            track.BackgroundColor3 = Color3.fromRGB(70, 190, 140)
            TweenService:Create(knob, TweenInfo.new(0.15), {
                Position = UDim2.new(1, -25, 0.5, -11)}):Play()
        else
            track.BackgroundColor3 = Color3.fromRGB(70, 78, 100)
            TweenService:Create(knob, TweenInfo.new(0.15), {
                Position = UDim2.new(0, 3, 0.5, -11)}):Play()
        end
    end
    render()
    track.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
           or input.UserInputType == Enum.UserInputType.Touch then
            on = not on
            render()
            if callback then callback(on) end
        end
    end)
    return row, {get = function() return on end, set = function(v) on = v render() end}
end

local function makeSlider(parent, label, minVal, maxVal, default, callback)
    local row = make("Frame", {
        Size = UDim2.new(1, 0, 0, 70),
        BackgroundColor3 = Color3.fromRGB(38, 44, 60),
        BorderSizePixel = 0,
    }, parent)
    make("UICorner", {CornerRadius = UDim.new(0, 8)}, row)
    make("TextLabel", {
        Text = label, Size = UDim2.new(1, -120, 0, 26),
        Position = UDim2.new(0, 12, 0, 4),
        BackgroundTransparency = 1,
        TextColor3 = Color3.fromRGB(230, 230, 240),
        Font = Enum.Font.GothamMedium, TextSize = 15,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, row)
    local valLbl = make("TextLabel", {
        Text = tostring(default), Size = UDim2.new(0, 100, 0, 26),
        Position = UDim2.new(1, -112, 0, 4),
        BackgroundTransparency = 1,
        TextColor3 = Color3.fromRGB(120, 200, 170),
        Font = Enum.Font.GothamBold, TextSize = 15,
        TextXAlignment = Enum.TextXAlignment.Right,
    }, row)
    local bar = make("Frame", {
        Size = UDim2.new(1, -24, 0, 8),
        Position = UDim2.new(0, 12, 0, 40),
        BackgroundColor3 = Color3.fromRGB(60, 66, 86),
        BorderSizePixel = 0,
    }, row)
    make("UICorner", {CornerRadius = UDim.new(0, 4)}, bar)
    local fill = make("Frame", {
        Size = UDim2.new(0.5, 0, 1, 0),
        BackgroundColor3 = Color3.fromRGB(90, 190, 145),
        BorderSizePixel = 0,
    }, bar)
    make("UICorner", {CornerRadius = UDim.new(0, 4)}, fill)
    local knob = make("Frame", {
        Size = UDim2.new(0, 18, 0, 18),
        Position = UDim2.new(0.5, -9, 0.5, -9),
        BackgroundColor3 = Color3.fromRGB(240, 240, 250),
        BorderSizePixel = 0,
    }, bar)
    make("UICorner", {CornerRadius = UDim.new(0, 9)}, knob)
    local value = default
    local function setValue(v)
        v = math.clamp(v, minVal, maxVal)
        value = v
        local t = (v - minVal) / (maxVal - minVal)
        fill.Size = UDim2.new(t, 0, 1, 0)
        knob.Position = UDim2.new(t, -9, 0.5, -9)
        valLbl.Text = tostring(math.floor(v))
        if callback then callback(v) end
    end
    setValue(default)
    local dragging = false
    local function updateFromX(x)
        local rel = (x - bar.AbsolutePosition.X) / math.max(1, bar.AbsoluteSize.X)
        rel = math.clamp(rel, 0, 1)
        setValue(minVal + rel * (maxVal - minVal))
    end
    bar.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
           or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true
            updateFromX(input.Position.X)
        end
    end)
    UserInputService.InputChanged:Connect(function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement
           or input.UserInputType == Enum.UserInputType.Touch) then
            updateFromX(input.Position.X)
        end
    end)
    UserInputService.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
           or input.UserInputType == Enum.UserInputType.Touch then
            dragging = false
        end
    end)
    return row, {get = function() return value end, set = setValue}
end

--=============== VEHICLE CAPTURE (v3) ===============
local function collectParts(model)
    local parts = {}
    for _, d in ipairs(model:GetDescendants()) do
        if d:IsA("BasePart") then table.insert(parts, d) end
    end
    return parts
end

local function pickPrimaryPart(model, parts)
    if model.PrimaryPart and model.PrimaryPart:IsA("BasePart") then
        return model.PrimaryPart
    end
    for _, p in ipairs(parts) do
        if p:IsA("VehicleSeat") then return p end
    end
    table.sort(parts, function(a, b)
        return a.Size.Magnitude > b.Size.Magnitude
    end)
    return parts[1]
end

local function findVehicleModel(seat)
    if not seat then return nil end
    -- walk up; model that contains a VehicleSeat is the vehicle
    local current = seat.Parent
    while current and current ~= Workspace do
        if current:IsA("Model") then
            local hasSeat = current:FindFirstChildWhichIsA("VehicleSeat", true)
            local hasHumanoid = current:FindFirstChildWhichIsA("Humanoid")
            if hasSeat and not hasHumanoid then
                return current
            end
        end
        current = current.Parent
    end
    return nil
end

local function saveAndDestroyConstraints(model)
    State.savedConstraints = {}
    for _, d in ipairs(model:GetDescendants()) do
        if d:IsA("WeldConstraint") or d:IsA("Weld")
           or d:IsA("Motor6D") or d:IsA("HingeConstraint")
           or d:IsA("Motor") then
            table.insert(State.savedConstraints, {
                class = d.ClassName,
                parent = d.Parent,
                props = {
                    Part0 = d.Part0, Part1 = d.Part1,
                    C0 = d.C0, C1 = d.C1,
                    Parent = d.Parent,
                },
                -- full clone for welds is hard; we just remember it existed
            })
            d.Enabled = false
        end
    end
    -- for WeldConstraint disable is enough; for Motor6D there's no Enabled so we skip
end

local function unanchorParts(parts)
    State.anchorsOrig = {}
    for _, p in ipairs(parts) do
        State.anchorsOrig[p] = p.Anchored
        p.Anchored = false
    end
end

local function restoreAnchors()
    for p, orig in pairs(State.anchorsOrig) do
        if p and p.Parent then p.Anchored = orig end
    end
    State.anchorsOrig = {}
end

local function captureVehicle(seat)
    if not seat or not seat.Parent then return end
    local veh = findVehicleModel(seat)
    if not veh then
        log("Seat found but no vehicle model.")
        return
    end

    local parts = collectParts(veh)
    if #parts == 0 then
        log("Vehicle model has no parts.")
        return
    end

    local primary = pickPrimaryPart(veh, parts)
    if not primary then
        log("Could not pick primary part.")
        return
    end

    -- store offsets from primary part
    State.parts = {}
    local primaryCF = primary.CFrame
    for _, p in ipairs(parts) do
        State.parts[p] = primaryCF:ToObjectSpace(p.CFrame)
    end

    State.vehicle = veh
    State.seat = seat
    State.vFlingBase = nil
    State.vFlingAngle = 0
    State.primary = primary

    -- disable anchoring so we can move it
    unanchorParts(parts)

    -- disable physics constraints that fight us
    saveAndDestroyConstraints(veh)

    -- set network ownership to local client
    for _, p in ipairs(parts) do
        pcall(function() p:SetNetworkOwner(localPlayer) end)
    end

    log("Captured: " .. veh.Name .. " (" .. #parts .. " parts, primary=" .. primary.Name .. ")")
end

--=============== MOVE WHOLE MODEL ===============
local function moveVehicleTo(newPrimaryCF)
    local veh = State.vehicle
    local primary = State.primary
    if not veh or not primary or not primary.Parent then return end
    if #State.parts == 0 then return end

    -- manually set every part relative to primary's new CFrame
    for p, offset in pairs(State.parts) do
        if p and p.Parent then
            pcall(function()
                p.CFrame = newPrimaryCF * offset
            end)
        end
    end
end

local function rotateVehicleBy(rotCFrame)
    local primary = State.primary
    if not primary then return end
    local newCF = primary.CFrame * rotCFrame
    moveVehicleTo(newCF)
end

local function offsetVehicleBy(worldVec)
    local primary = State.primary
    if not primary then return end
    moveVehicleTo(primary.CFrame + worldVec)
end

--=============== SCANNER ===============
task.spawn(function()
    while task.wait(0.5) do
        local char = localPlayer.Character
        if char then
            local hum = char:FindFirstChildOfClass("Humanoid")
            if hum and hum.SeatPart and hum.SeatPart:IsA("VehicleSeat") then
                local veh = findVehicleModel(hum.SeatPart)
                if veh and veh ~= State.vehicle then
                    captureVehicle(hum.SeatPart)
                end
            end
        end
    end
end)

--=============== FEATURE LOOPS ===============
RunService.Heartbeat:Connect(function(dt)
    if not State.vehicle or not State.primary or not State.primary.Parent then return end

    if State.fly then
        local look = camera.CFrame.LookVector
        local right = camera.CFrame.RightVector
        local up = Vector3.new(0, 1, 0)
        local inp = State.flyInput
        local dir = look * (inp.f - inp.b)
            + right * (inp.r - inp.l)
            + up * (inp.u - inp.d)
        if dir.Magnitude > 0.01 then
            local speed = State.flyPower * FLY_MULT
            offsetVehicleBy(dir.Unit * speed * dt)
        end
    end

    if State.myLook then
        local look = camera.CFrame.LookVector
        local primary = State.primary
        local pos = primary.Position
        local target = CFrame.lookAt(pos, pos + look)
        local current = primary.CFrame
        local alpha = math.min(1, dt * 6)
        local newCF = current:Lerp(target, alpha)
        moveVehicleTo(newCF)
    end

    if State.spin and not State.vFling then
        local rad = State.spinPower * SPIN_MULT
        rotateVehicleBy(CFrame.Angles(0, rad * dt, 0))
    end

    if State.vFling then
        if not State.vFlingBase then
            State.vFlingBase = State.primary.CFrame
            State.vFlingAngle = 0
        end
        State.vFlingAngle = State.vFlingAngle + dt * State.vFlingPower * SPIN_MULT
        local baseCF = State.vFlingBase
        local spin = CFrame.Angles(0, State.vFlingAngle, 0)
        local target = CFrame.new(baseCF.Position) * spin * baseCF.Rotation
        moveVehicleTo(target)

        local radius = 15
        for _, p in ipairs(Players:GetPlayers()) do
            if p ~= localPlayer and p.Character then
                local hrp = p.Character:FindFirstChild("HumanoidRootPart")
                if hrp then
                    local diff = hrp.Position - baseCF.Position
                    local dist = diff.Magnitude
                    if dist < radius and dist > 0.1 then
                        local dir = diff.Unit
                        hrp.AssemblyLinearVelocity =
                            (dir + Vector3.new(0, 0.8, 0)).Unit * 900
                    end
                end
            end
        end
    else
        State.vFlingBase = nil
        State.vFlingAngle = 0
    end

    if State.loopFling and #State.loopTargets > 0 then
        local now = os.clock()
        if now - State.loopLastLaunch >= 1.5 then
            local idx = (State.loopCycle % #State.loopTargets) + 1
            local target = State.loopTargets[idx]
            if target and target.Parent and target.Character then
                local hrp = target.Character:FindFirstChild("HumanoidRootPart")
                if hrp then
                    local primary = State.primary
                    local diff = hrp.Position - primary.Position
                    local dist = diff.Magnitude
                    if dist > 8 then
                        local dir = diff.Unit
                        offsetVehicleBy(dir * 250 * dt)
                    else
                        hrp.AssemblyLinearVelocity = Vector3.new(0, 1200, 0)
                        State.loopCycle = State.loopCycle + 1
                        State.loopLastLaunch = now
                    end
                end
            else
                State.loopCycle = State.loopCycle + 1
            end
        end
    end
end)

--=============== CLICK FLING ===============
UserInputService.InputBegan:Connect(function(input, processed)
    if processed then return end
    if not State.clickFling then return end
    if not State.vehicle or not State.primary then return end
    if input.UserInputType ~= Enum.UserInputType.MouseButton1
       and input.UserInputType ~= Enum.UserInputType.Touch then return end

    local target = mouse.Target
    if not target then return end
    local char = target:FindFirstAncestorOfClass("Model")
    if not char then return end
    if char == localPlayer.Character then return end
    if not char:FindFirstChildOfClass("Humanoid") then return end
    local hrp = char:FindFirstChild("HumanoidRootPart")
    if not hrp then return end

    local dir = hrp.Position - State.primary.Position
    dir = Vector3.new(dir.X, 0, dir.Z)
    if dir.Magnitude < 0.1 then dir = Vector3.new(1, 0, 0) end
    dir = dir.Unit
    hrp.AssemblyLinearVelocity = dir * 1000 + Vector3.new(0, 600, 0)
end)

--=============== NOCLIP ===============
local function setNoclip(enabled)
    if not State.vehicle then return end
    local parts = collectParts(State.vehicle)
    if enabled then
        State.noclipOrig = {}
        for _, p in ipairs(parts) do
            State.noclipOrig[p] = p.CanCollide
            p.CanCollide = false
        end
    else
        for p, orig in pairs(State.noclipOrig) do
            if p and p.Parent then p.CanCollide = orig end
        end
        State.noclipOrig = {}
    end
end

--=============== ESP ===============
local function clearESPHighlights()
    for _, hl in pairs(State.espHighlights) do
        if hl and hl.Parent then hl:Destroy() end
    end
    State.espHighlights = {}
end

local function refreshESP()
    clearESPHighlights()
    if not State.esp then return end
    for _, player in ipairs(State.espTargets) do
        if player and player.Character then
            local ok, hl = pcall(Instance.new, "Highlight")
            if ok and hl then
                hl.Adornee = player.Character
                hl.FillColor = Color3.fromRGB(255, 60, 80)
                hl.OutlineColor = Color3.fromRGB(255, 200, 80)
                hl.FillTransparency = 0.4
                hl.OutlineTransparency = 0
                pcall(function() hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop end)
                hl.Parent = player.Character
                State.espHighlights[player] = hl
            end
        end
    end
end

local function addESPTarget(player)
    if not table.find(State.espTargets, player) then
        table.insert(State.espTargets, player)
        refreshESP()
    end
end

local function removeESPTarget(player)
    local idx = table.find(State.espTargets, player)
    if idx then table.remove(State.espTargets, idx) end
    refreshESP()
end

Players.PlayerAdded:Connect(function(p)
    p.CharacterAdded:Connect(function()
        if State.esp and table.find(State.espTargets, p) then
            refreshESP()
        end
    end)
end)

--=============== UI ===============
local function buildUI()
    local gui = Instance.new("ScreenGui")
    gui.Name = "CarMenuGui"
    gui.ResetOnSpawn = false
    pcall(function() gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling end)
    gui.Parent = localPlayer:WaitForChild("PlayerGui")
    State.gui = gui

    local main = make("Frame", {
        Name = "MainFrame",
        Size = UDim2.new(0, 340, 0, 500),
        Position = UDim2.new(0.5, -170, 0.5, -250),
        BackgroundColor3 = Color3.fromRGB(24, 28, 40),
        BorderSizePixel = 0,
    }, gui)
    State.mainFrame = main
    make("UICorner", {CornerRadius = UDim.new(0, 14)}, main)
    make("UIStroke", {Color = Color3.fromRGB(60, 70, 100), Thickness = 1}, main)

    local header = make("Frame", {
        Name = "Header",
        Size = UDim2.new(1, 0, 0, 44),
        BackgroundColor3 = Color3.fromRGB(30, 36, 52),
        BorderSizePixel = 0,
    }, main)
    make("UICorner", {CornerRadius = UDim.new(0, 14)}, header)
    make("Frame", {
        Size = UDim2.new(1, 0, 0, 14),
        Position = UDim2.new(0, 0, 1, -14),
        BackgroundColor3 = Color3.fromRGB(30, 36, 52),
        BorderSizePixel = 0,
    }, header)
    make("TextLabel", {
        Text = "Car Menu",
        Size = UDim2.new(1, -60, 1, 0),
        Position = UDim2.new(0, 16, 0, 0),
        BackgroundTransparency = 1,
        TextColor3 = Color3.fromRGB(235, 235, 245),
        Font = Enum.Font.GothamBold, TextSize = 16,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, header)
    local closeBtn = make("TextButton", {
        Text = "×", Size = UDim2.new(0, 32, 0, 32),
        Position = UDim2.new(1, -40, 0.5, -16),
        BackgroundColor3 = Color3.fromRGB(60, 66, 90),
        TextColor3 = Color3.fromRGB(240, 240, 250),
        Font = Enum.Font.GothamBold, TextSize = 20,
        BorderSizePixel = 0, Parent = header,
    })
    make("UICorner", {CornerRadius = UDim.new(0, 8)}, closeBtn)
    closeBtn.MouseButton1Click:Connect(function() gui.Enabled = false end)
    makeDraggable(main, header)

    -- status bar
    local status = make("Frame", {
        Size = UDim2.new(1, -16, 0, 34),
        Position = UDim2.new(0, 8, 0, 48),
        BackgroundColor3 = Color3.fromRGB(20, 24, 34),
        BorderSizePixel = 0,
    }, main)
    make("UICorner", {CornerRadius = UDim.new(0, 6)}, status)
    local statusLbl = make("TextLabel", {
        Text = "Waiting for vehicle capture...",
        Size = UDim2.new(1, -12, 1, 0),
        Position = UDim2.new(0, 6, 0, 0),
        BackgroundTransparency = 1,
        TextColor3 = Color3.fromRGB(150, 200, 180),
        Font = Enum.Font.Gotham, TextSize = 11,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
    }, status)
    State.statusLabel = statusLbl

    -- tab bar
    local tabBar = make("Frame", {
        Size = UDim2.new(1, 0, 0, 40),
        Position = UDim2.new(0, 0, 0, 86),
        BackgroundColor3 = Color3.fromRGB(20, 24, 34),
        BorderSizePixel = 0,
    }, main)
    local tabScroll = make("ScrollingFrame", {
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundTransparency = 1, BorderSizePixel = 0,
        ScrollBarThickness = 2,
        ScrollBarImageColor3 = Color3.fromRGB(70, 190, 140),
        CanvasSize = UDim2.new(0, 0, 0, 0),
    }, tabBar)
    pcall(function()
        tabScroll.AutomaticCanvasSize = Enum.AutomaticSize.X
    end)
    tabScroll.ScrollingDirection = Enum.ScrollingDirection.X
    make("UIListLayout", {
        FillDirection = Enum.FillDirection.Horizontal,
        SortOrder = Enum.SortOrder.LayoutOrder,
        Padding = UDim.new(0, 4),
        VerticalAlignment = Enum.VerticalAlignment.Center,
    }, tabScroll)
    make("UIPadding", {
        PaddingLeft = UDim.new(0, 8),
        PaddingRight = UDim.new(0, 8),
    }, tabScroll)

    -- content area
    local contentArea = make("Frame", {
        Size = UDim2.new(1, -16, 1, -136),
        Position = UDim2.new(0, 8, 0, 128),
        BackgroundColor3 = Color3.fromRGB(28, 33, 46),
        BorderSizePixel = 0,
    }, main)
    make("UICorner", {CornerRadius = UDim.new(0, 10)}, contentArea)

    local tabButtons = {}
    local contentFrames = {}
    local function showTab(name)
        for n, fr in pairs(contentFrames) do fr.Visible = (n == name) end
        for n, btn in pairs(tabButtons) do
            if n == name then
                btn.BackgroundColor3 = Color3.fromRGB(70, 190, 140)
                btn.TextColor3 = Color3.fromRGB(20, 24, 34)
            else
                btn.BackgroundColor3 = Color3.fromRGB(40, 46, 64)
                btn.TextColor3 = Color3.fromRGB(220, 220, 230)
            end
        end
    end

    for _, name in ipairs(State.tabOrder) do
        local btn = make("TextButton", {
            Text = name, Size = UDim2.new(0, 78, 0, 30),
            BackgroundColor3 = Color3.fromRGB(40, 46, 64),
            TextColor3 = Color3.fromRGB(220, 220, 230),
            Font = Enum.Font.GothamMedium, TextSize = 13,
            BorderSizePixel = 0, AutoButtonColor = true,
        }, tabScroll)
        make("UICorner", {CornerRadius = UDim.new(0, 8)}, btn)
        btn.MouseButton1Click:Connect(function() showTab(name) end)
        tabButtons[name] = btn

        local frame = make("ScrollingFrame", {
            Name = name .. "Frame",
            Size = UDim2.new(1, -16, 1, -16),
            Position = UDim2.new(0, 8, 0, 8),
            BackgroundTransparency = 1, BorderSizePixel = 0,
            ScrollBarThickness = 3,
            ScrollBarImageColor3 = Color3.fromRGB(70, 190, 140),
            CanvasSize = UDim2.new(0, 0, 0, 0),
        }, contentArea)
        pcall(function()
            frame.AutomaticCanvasSize = Enum.AutomaticSize.Y
        end)
        make("UIListLayout", {
            SortOrder = Enum.SortOrder.LayoutOrder,
            Padding = UDim.new(0, 8),
        }, frame)
        contentFrames[name] = frame
        State.content[name] = frame
    end

    showTab("Fly")
    State.tabs = tabButtons
    State.content = contentFrames
    return gui, main
end

--=============== TAB BUILDERS ===============
local function buildFlyTab(parent)
    makeToggle(parent, "Enable Vehicle Fly", false, function(on)
        State.fly = on
        if on then
            if not State.miniPanel then
                State.miniPanel = buildMiniPanel()
            end
            State.miniPanel.Visible = true
        else
            if State.miniPanel then State.miniPanel.Visible = false end
        end
    end)
    makeSlider(parent, "Fly Power", 1, MAX_POWER, 100, function(v)
        State.flyPower = v
    end)
    make("TextLabel", {
        Text = "Sit in the vehicle once. Then use mini panel to fly.",
        Size = UDim2.new(1, 0, 0, 50),
        BackgroundColor3 = Color3.fromRGB(38, 44, 60),
        TextColor3 = Color3.fromRGB(150, 160, 180),
        Font = Enum.Font.Gotham, TextSize = 12, TextWrapped = true,
    }, parent)
end

local function buildMyLookTab(parent)
    makeToggle(parent, "Enable MyLook", false, function(on)
        State.myLook = on
    end)
    make("TextLabel", {
        Text = "Vehicle smoothly follows your camera direction.",
        Size = UDim2.new(1, 0, 0, 50),
        BackgroundColor3 = Color3.fromRGB(38, 44, 60),
        TextColor3 = Color3.fromRGB(150, 160, 180),
        Font = Enum.Font.Gotham, TextSize = 12, TextWrapped = true,
    }, parent)
end

local function buildNoclipTab(parent)
    makeToggle(parent, "Enable Vehicle Noclip", false, function(on)
        State.noclip = on
        setNoclip(on)
    end)
    make("TextLabel", {
        Text = "Vehicle passes through walls and obstacles.",
        Size = UDim2.new(1, 0, 0, 50),
        BackgroundColor3 = Color3.fromRGB(38, 44, 60),
        TextColor3 = Color3.fromRGB(150, 160, 180),
        Font = Enum.Font.Gotham, TextSize = 12, TextWrapped = true,
    }, parent)
end

local function buildSpinTab(parent)
    makeToggle(parent, "Enable Vehicle Spin", false, function(on)
        State.spin = on
    end)
    makeSlider(parent, "Spin Power", 1, MAX_POWER, 100, function(v)
        State.spinPower = v
    end)
end

local function buildFlingTab(parent)
    make("TextLabel", {
        Text = "Vehicle Fling",
        Size = UDim2.new(1, 0, 0, 28), BackgroundTransparency = 1,
        TextColor3 = Color3.fromRGB(120, 200, 170),
        Font = Enum.Font.GothamBold, TextSize = 14,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, parent)
    makeToggle(parent, "Enable Vehicle Fling", false, function(on)
        State.vFling = on
    end)
    makeSlider(parent, "Fling Spin Power", 1, MAX_POWER, 100, function(v)
        State.vFlingPower = v
    end)
    make("Frame", {
        Size = UDim2.new(1, 0, 0, 1),
        BackgroundColor3 = Color3.fromRGB(60, 70, 90),
        BorderSizePixel = 0,
    }, parent)
    make("TextLabel", {
        Text = "Click Fling",
        Size = UDim2.new(1, 0, 0, 28), BackgroundTransparency = 1,
        TextColor3 = Color3.fromRGB(120, 200, 170),
        Font = Enum.Font.GothamBold, TextSize = 14,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, parent)
    makeToggle(parent, "Enable Click Fling", false, function(on)
        State.clickFling = on
    end)
    make("TextLabel", {
        Text = "Tap/click a player to launch them.",
        Size = UDim2.new(1, 0, 0, 40),
        BackgroundColor3 = Color3.fromRGB(38, 44, 60),
        TextColor3 = Color3.fromRGB(150, 160, 180),
        Font = Enum.Font.Gotham, TextSize = 12, TextWrapped = true,
    }, parent)
    make("Frame", {
        Size = UDim2.new(1, 0, 0, 1),
        BackgroundColor3 = Color3.fromRGB(60, 70, 90),
        BorderSizePixel = 0,
    }, parent)
    make("TextLabel", {
        Text = "Loop Fling",
        Size = UDim2.new(1, 0, 0, 28), BackgroundTransparency = 1,
        TextColor3 = Color3.fromRGB(120, 200, 170),
        Font = Enum.Font.GothamBold, TextSize = 14,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, parent)
    makeToggle(parent, "Enable Loop Fling", false, function(on)
        State.loopFling = on
        State.loopCycle = 0
        State.loopLastLaunch = 0
    end)
    local listFrame = make("Frame", {
        Size = UDim2.new(1, 0, 0, 180),
        BackgroundColor3 = Color3.fromRGB(32, 38, 52),
        BorderSizePixel = 0,
    }, parent)
    make("UICorner", {CornerRadius = UDim.new(0, 8)}, listFrame)
    make("TextLabel", {
        Text = "Select Targets",
        Size = UDim2.new(1, -16, 0, 24),
        Position = UDim2.new(0, 8, 0, 4),
        BackgroundTransparency = 1,
        TextColor3 = Color3.fromRGB(180, 190, 210),
        Font = Enum.Font.GothamBold, TextSize = 12,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, listFrame)
    local scroll = make("ScrollingFrame", {
        Size = UDim2.new(1, -16, 1, -34),
        Position = UDim2.new(0, 8, 0, 28),
        BackgroundTransparency = 1, BorderSizePixel = 0,
        ScrollBarThickness = 2,
        ScrollBarImageColor3 = Color3.fromRGB(70, 190, 140),
        CanvasSize = UDim2.new(0, 0, 0, 0),
    }, listFrame)
    pcall(function() scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y end)
    make("UIListLayout", {
        SortOrder = Enum.SortOrder.LayoutOrder,
        Padding = UDim.new(0, 4),
    }, scroll)
    local function refreshTargetList()
        for _, child in ipairs(scroll:GetChildren()) do
            if child:IsA("TextButton") then child:Destroy() end
        end
        for _, p in ipairs(Players:GetPlayers()) do
            if p ~= localPlayer then
                local isSel = table.find(State.loopTargets, p) ~= nil
                local btn = make("TextButton", {
                    Text = p.DisplayName .. (isSel and "  [ON]" or ""),
                    Size = UDim2.new(1, 0, 0, 30),
                    BackgroundColor3 = isSel and Color3.fromRGB(70, 190, 140)
                        or Color3.fromRGB(48, 54, 74),
                    TextColor3 = Color3.fromRGB(230, 230, 240),
                    Font = Enum.Font.GothamMedium, TextSize = 13,
                    BorderSizePixel = 0, AutoButtonColor = true,
                }, scroll)
                make("UICorner", {CornerRadius = UDim.new(0, 6)}, btn)
                btn.MouseButton1Click:Connect(function()
                    local idx = table.find(State.loopTargets, p)
                    if idx then table.remove(State.loopTargets, idx)
                    else table.insert(State.loopTargets, p) end
                    refreshTargetList()
                end)
            end
        end
    end
    refreshTargetList()
    Players.PlayerAdded:Connect(refreshTargetList)
    Players.PlayerRemoving:Connect(function(p)
        local idx = table.find(State.loopTargets, p)
        if idx then table.remove(State.loopTargets, idx) end
        refreshTargetList()
    end)
end

local function buildESPTab(parent)
    makeToggle(parent, "Enable ESP", false, function(on)
        State.esp = on
        refreshESP()
    end)
    local listFrame = make("Frame", {
        Size = UDim2.new(1, 0, 0, 220),
        BackgroundColor3 = Color3.fromRGB(32, 38, 52),
        BorderSizePixel = 0,
    }, parent)
    make("UICorner", {CornerRadius = UDim.new(0, 8)}, listFrame)
    make("TextLabel", {
        Text = "ESP Targets",
        Size = UDim2.new(1, -16, 0, 24),
        Position = UDim2.new(0, 8, 0, 4),
        BackgroundTransparency = 1,
        TextColor3 = Color3.fromRGB(180, 190, 210),
        Font = Enum.Font.GothamBold, TextSize = 12,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, listFrame)
    local scroll = make("ScrollingFrame", {
        Size = UDim2.new(1, -16, 1, -34),
        Position = UDim2.new(0, 8, 0, 28),
        BackgroundTransparency = 1, BorderSizePixel = 0,
        ScrollBarThickness = 2,
        ScrollBarImageColor3 = Color3.fromRGB(70, 190, 140),
        CanvasSize = UDim2.new(0, 0, 0, 0),
    }, listFrame)
    pcall(function() scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y end)
    make("UIListLayout", {
        SortOrder = Enum.SortOrder.LayoutOrder,
        Padding = UDim.new(0, 4),
    }, scroll)
    local function refreshESPTargetList()
        for _, child in ipairs(scroll:GetChildren()) do
            if child:IsA("TextButton") then child:Destroy() end
        end
        for _, p in ipairs(Players:GetPlayers()) do
            if p ~= localPlayer then
                local isSel = table.find(State.espTargets, p) ~= nil
                local btn = make("TextButton", {
                    Text = p.DisplayName .. (isSel and "  [ON]" or ""),
                    Size = UDim2.new(1, 0, 0, 30),
                    BackgroundColor3 = isSel and Color3.fromRGB(70, 190, 140)
                        or Color3.fromRGB(48, 54, 74),
                    TextColor3 = Color3.fromRGB(230, 230, 240),
                    Font = Enum.Font.GothamMedium, TextSize = 13,
                    BorderSizePixel = 0, AutoButtonColor = true,
                }, scroll)
                make("UICorner", {CornerRadius = UDim.new(0, 6)}, btn)
                btn.MouseButton1Click:Connect(function()
                    if isSel then removeESPTarget(p) else addESPTarget(p) end
                    refreshESPTargetList()
                end)
            end
        end
    end
    refreshESPTargetList()
    Players.PlayerAdded:Connect(refreshESPTargetList)
    Players.PlayerRemoving:Connect(function(p)
        removeESPTarget(p)
        refreshESPTargetList()
    end)
end

local function buildSettingsTab(parent)
    make("TextLabel", {
        Text = "Menu Controls",
        Size = UDim2.new(1, 0, 0, 28), BackgroundTransparency = 1,
        TextColor3 = Color3.fromRGB(120, 200, 170),
        Font = Enum.Font.GothamBold, TextSize = 14,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, parent)
    makeButton(parent, "Shutdown Menu (disable all)", UDim2.new(1, 0, 0, 50), function()
        State.fly = false
        State.myLook = false
        State.spin = false
        State.vFling = false
        State.clickFling = false
        State.loopFling = false
        if State.noclip then setNoclip(false) end
        State.noclip = false
        State.esp = false
        clearESPHighlights()
        State.espTargets = {}
        if State.miniPanel then State.miniPanel.Visible = false end
        if State.gui then State.gui.Enabled = false end
        if not State.reopenBtn then
            local rb = make("TextButton", {
                Text = "Car Menu",
                Size = UDim2.new(0, 90, 0, 36),
                Position = UDim2.new(0, 12, 0, 12),
                BackgroundColor3 = Color3.fromRGB(70, 190, 140),
                TextColor3 = Color3.fromRGB(20, 24, 34),
                Font = Enum.Font.GothamBold, TextSize = 13,
                BorderSizePixel = 0, Parent = State.gui,
            })
            make("UICorner", {CornerRadius = UDim.new(0, 8)}, rb)
            rb.MouseButton1Click:Connect(function()
                State.gui.Enabled = true
            end)
            State.reopenBtn = rb
        end
        State.reopenBtn.Visible = true
    end, Color3.fromRGB(180, 60, 70))
    makeButton(parent, "Hide Menu (features keep running)", UDim2.new(1, 0, 0, 50), function()
        if State.gui then State.gui.Enabled = false end
    end)
end

--=============== MINI PANEL ===============
function buildMiniPanel()
    if State.miniPanel then return State.miniPanel end
    local panel = make("Frame", {
        Name = "MiniPanel",
        Size = UDim2.new(0, 210, 0, 260),
        Position = UDim2.new(0, 12, 0, 60),
        BackgroundColor3 = Color3.fromRGB(24, 28, 40),
        BorderSizePixel = 0, Parent = State.gui,
    })
    make("UICorner", {CornerRadius = UDim.new(0, 12)}, panel)
    make("UIStroke", {Color = Color3.fromRGB(60, 70, 100), Thickness = 1}, panel)
    local header = make("Frame", {
        Size = UDim2.new(1, 0, 0, 32),
        BackgroundColor3 = Color3.fromRGB(30, 36, 52),
        BorderSizePixel = 0, Parent = panel,
    })
    make("UICorner", {CornerRadius = UDim.new(0, 12)}, header)
    make("TextLabel", {
        Text = "Fly Controls",
        Size = UDim2.new(1, -40, 1, 0),
        Position = UDim2.new(0, 12, 0, 0),
        BackgroundTransparency = 1,
        TextColor3 = Color3.fromRGB(230, 230, 240),
        Font = Enum.Font.GothamBold, TextSize = 13,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, header)
    local closeX = make("TextButton", {
        Text = "×", Size = UDim2.new(0, 26, 0, 26),
        Position = UDim2.new(1, -30, 0.5, -13),
        BackgroundColor3 = Color3.fromRGB(60, 66, 90),
        TextColor3 = Color3.fromRGB(240, 240, 250),
        Font = Enum.Font.GothamBold, TextSize = 16,
        BorderSizePixel = 0, Parent = header,
    })
    make("UICorner", {CornerRadius = UDim.new(0, 6)}, closeX)
    closeX.MouseButton1Click:Connect(function()
        panel.Visible = false
        State.fly = false
    end)
    makeDraggable(panel, header)
    local grid = make("Frame", {
        Size = UDim2.new(1, -16, 1, -40),
        Position = UDim2.new(0, 8, 0, 36),
        BackgroundTransparency = 1,
    }, panel)
    local btnSize = UDim2.new(0, 62, 0, 62)
    local function holdButton(pos, text, inputKey)
        local btn = make("TextButton", {
            Text = text, Size = btnSize, Position = pos,
            BackgroundColor3 = Color3.fromRGB(50, 58, 80),
            TextColor3 = Color3.fromRGB(230, 230, 240),
            Font = Enum.Font.GothamBold, TextSize = 14,
            BorderSizePixel = 0, AutoButtonColor = false,
            Parent = grid,
        })
        make("UICorner", {CornerRadius = UDim.new(0, 10)}, btn)
        local function press()
            State.flyInput[inputKey] = 1
            btn.BackgroundColor3 = Color3.fromRGB(70, 190, 140)
        end
        local function release()
            State.flyInput[inputKey] = 0
            btn.BackgroundColor3 = Color3.fromRGB(50, 58, 80)
        end
        btn.InputBegan:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1
               or input.UserInputType == Enum.UserInputType.Touch then
                press()
            end
        end)
        btn.InputEnded:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1
               or input.UserInputType == Enum.UserInputType.Touch then
                release()
            end
        end)
    end
    holdButton(UDim2.new(0, 0, 0, 0), "UP", "u")
    holdButton(UDim2.new(0, 68, 0, 0), "FWD", "f")
    holdButton(UDim2.new(0, 136, 0, 0), "DOWN", "d")
    holdButton(UDim2.new(0, 0, 0, 68), "LEFT", "l")
    holdButton(UDim2.new(0, 136, 0, 68), "RIGHT", "r")
    holdButton(UDim2.new(0, 68, 0, 136), "BACK", "b")
    return panel
end

--=============== BUILD ===============
local ok, err = pcall(function()
    local gui, main = buildUI()
    buildFlyTab(State.content["Fly"])
    buildMyLookTab(State.content["MyLook"])
    buildNoclipTab(State.content["Noclip"])
    buildSpinTab(State.content["Spin"])
    buildFlingTab(State.content["Fling"])
    buildESPTab(State.content["ESP"])
    buildSettingsTab(State.content["Settings"])
end)
if not ok then
    warn("[CarMenu] Build error: " .. tostring(err))
end

log("Ready. Sit in a car once to capture.")
