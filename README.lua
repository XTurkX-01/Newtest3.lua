--===========================================================
-- CAR MENU v4 - SF90/Life Together tuned
-- Anchors all parts + kills constraints = deterministic movement
--===========================================================

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local lp = Players.LocalPlayer
local cam = Workspace.CurrentCamera
local mouse = lp:GetMouse()

local MAX_POWER = 100000
local FLY_MULT = 0.08
local SPIN_MULT = 0.008

local State = {
    vehicle = nil, seat = nil, primary = nil,
    parts = {},           -- {[part] = offsetCFrame}
    savedCollide = {},    -- {[part] = CanCollide}
    savedCollideGrp = {}, -- {[part] = CollisionGroup}
    killList = {},        -- constraints destroyed
    fly = false, flyPower = 100,
    myLook = false,
    noclip = false,
    spin = false, spinPower = 100,
    vFling = false, vFlingPower = 100, vFlingBase = nil, vFlingAngle = 0,
    clickFling = false,
    loopFling = false, loopTargets = {}, loopCycle = 0, loopLast = 0,
    walkFling = false,
    esp = false, espTargets = {}, espHLs = {},
    flyInput = {f=0,b=0,l=0,r=0,u=0,d=0},
    gui = nil, mainFrame = nil, miniPanel = nil,
    reopenBtn = nil, statusLabel = nil,
    content = {}, tabs = {},
    tabOrder = {"Fly","Look","Noclip","Spin","Fling","ESP","Set"},
}

--=============== UTIL ===============
local function make(class, props, parent)
    local inst = Instance.new(class)
    for k, v in pairs(props) do
        pcall(function() inst[k] = v end)
    end
    if parent then inst.Parent = parent end
    return inst
end

local function log(msg)
    print("[CarMenu] " .. tostring(msg))
    if State.statusLabel then
        pcall(function() State.statusLabel.Text = tostring(msg) end)
    end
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
            local c
            c = input.Changed:Connect(function()
                if input.UserInputState == Enum.UserInputState.End then
                    dragging = false
                    c:Disconnect()
                end
            end)
        end
    end)
    UserInputService.InputChanged:Connect(function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement
           or input.UserInputType == Enum.UserInputType.Touch) then
            local d = input.Position - dragStart
            frame.Position = UDim2.new(
                startPos.X.Scale, startPos.X.Offset + d.X,
                startPos.Y.Scale, startPos.Y.Offset + d.Y)
        end
    end)
end

local function makeButton(parent, text, size, cb, col)
    local b = make("TextButton", {
        Text = text, Size = size,
        BackgroundColor3 = col or Color3.fromRGB(45, 52, 70),
        TextColor3 = Color3.fromRGB(240, 240, 245),
        Font = Enum.Font.GothamMedium, TextSize = 14,
        AutoButtonColor = true, BorderSizePixel = 0,
    }, parent)
    make("UICorner", {CornerRadius = UDim.new(0, 10)}, b)
    b.MouseButton1Click:Connect(cb)
    return b
end

local function makeToggle(parent, label, default, cb)
    local row = make("Frame", {
        Size = UDim2.new(1, 0, 0, 46),
        BackgroundColor3 = Color3.fromRGB(38, 44, 60),
        BorderSizePixel = 0,
    }, parent)
    make("UICorner", {CornerRadius = UDim.new(0, 8)}, row)
    make("TextLabel", {
        Text = label,
        Size = UDim2.new(1, -80, 1, 0),
        Position = UDim2.new(0, 12, 0, 0),
        BackgroundTransparency = 1,
        TextColor3 = Color3.fromRGB(230, 230, 240),
        Font = Enum.Font.GothamMedium, TextSize = 14,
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
            if cb then cb(on) end
        end
    end)
    return row, {get = function() return on end, set = function(v) on = v render() end}
end

local function makeSlider(parent, label, minV, maxV, default, cb)
    local row = make("Frame", {
        Size = UDim2.new(1, 0, 0, 62),
        BackgroundColor3 = Color3.fromRGB(38, 44, 60),
        BorderSizePixel = 0,
    }, parent)
    make("UICorner", {CornerRadius = UDim.new(0, 8)}, row)
    make("TextLabel", {
        Text = label,
        Size = UDim2.new(1, -120, 0, 24),
        Position = UDim2.new(0, 12, 0, 4),
        BackgroundTransparency = 1,
        TextColor3 = Color3.fromRGB(230, 230, 240),
        Font = Enum.Font.GothamMedium, TextSize = 14,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, row)
    local valLbl = make("TextLabel", {
        Text = tostring(default),
        Size = UDim2.new(0, 100, 0, 24),
        Position = UDim2.new(1, -112, 0, 4),
        BackgroundTransparency = 1,
        TextColor3 = Color3.fromRGB(120, 200, 170),
        Font = Enum.Font.GothamBold, TextSize = 14,
        TextXAlignment = Enum.TextXAlignment.Right,
    }, row)
    local bar = make("Frame", {
        Size = UDim2.new(1, -24, 0, 8),
        Position = UDim2.new(0, 12, 0, 36),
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
        v = math.clamp(v, minV, maxV)
        value = v
        local t = (v - minV) / (maxV - minV)
        fill.Size = UDim2.new(t, 0, 1, 0)
        knob.Position = UDim2.new(t, -9, 0.5, -9)
        valLbl.Text = tostring(math.floor(v))
        if cb then cb(v) end
    end
    setValue(default)
    local dragging = false
    local function upd(x)
        local rel = (x - bar.AbsolutePosition.X) / math.max(1, bar.AbsoluteSize.X)
        setValue(minV + math.clamp(rel, 0, 1) * (maxV - minV))
    end
    bar.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
           or input.UserInputType == Enum.UserInputType.Touch then
            dragging = true; upd(input.Position.X)
        end
    end)
    UserInputService.InputChanged:Connect(function(input)
        if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement
           or input.UserInputType == Enum.UserInputType.Touch) then
            upd(input.Position.X)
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

--=============== VEHICLE CAPTURE (v4) ===============
local function collectParts(model)
    local ps = {}
    for _, d in ipairs(model:GetDescendants()) do
        if d:IsA("BasePart") then table.insert(ps, d) end
    end
    return ps
end

local function pickPrimary(model, parts)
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

local function findVehicle(seat)
    if not seat then return nil end
    local cur = seat.Parent
    while cur and cur ~= Workspace do
        if cur:IsA("Model") then
            local hasSeat = cur:FindFirstChildWhichIsA("VehicleSeat", true)
            local hasHum = cur:FindFirstChildWhichIsA("Humanoid")
            if hasSeat and not hasHum then
                return cur
            end
        end
        cur = cur.Parent
    end
    return nil
end

local function killConstraints(model)
    -- destroy physics constraints that fight movement
    local toDestroy = {}
    for _, d in ipairs(model:GetDescendants()) do
        if d:IsA("WeldConstraint") or d:IsA("Weld")
           or d:IsA("Motor6D") or d:IsA("Motor")
           or d:IsA("SpringConstraint") or d:IsA("CylindricalConstraint")
           or d:IsA("HingeConstraint") or d:IsA("BallSocketConstraint")
           or d:IsA("PrismaticConstraint") or d:IsA("RopeConstraint")
           or d:IsA("BodyGyro") or d:IsA("BodyVelocity")
           or d:IsA("BodyPosition") or d:IsA("BodyForce")
           or d:IsA("BodyAngularVelocity") or d:IsA("BodyThrust")
           or d:IsA("AlignPosition") or d:IsA("AlignOrientation")
           or d:IsA("LinearVelocity") or d:IsA("AngularVelocity")
           or d:IsA("VectorForce") or d:IsA("Torque") then
            table.insert(toDestroy, d)
        end
    end
    for _, d in ipairs(toDestroy) do
        pcall(function() d:Destroy() end)
    end
    return #toDestroy
end

local function capture(seat)
    if not seat or not seat.Parent then return end
    local veh = findVehicle(seat)
    if not veh then
        log("No vehicle found from seat.")
        return
    end
    local parts = collectParts(veh)
    if #parts == 0 then
        log("Vehicle has no parts.")
        return
    end
    local primary = pickPrimary(veh, parts)
    if not primary then
        log("Could not pick primary.")
        return
    end

    -- KILL constraints first
    local killed = killConstraints(veh)

    -- Store offsets + anchor + save original state
    State.parts = {}
    State.savedCollide = {}
    State.savedCollideGrp = {}
    local pcf = primary.CFrame
    for _, p in ipairs(parts) do
        State.parts[p] = pcf:ToObjectSpace(p.CFrame)
        State.savedCollide[p] = p.CanCollide
        pcall(function() State.savedCollideGrp[p] = p.CollisionGroup end)
        p.Anchored = true
    end

    State.vehicle = veh
    State.seat = seat
    State.primary = primary
    State.vFlingBase = nil
    State.vFlingAngle = 0

    log("OK " .. veh.Name .. " | " .. #parts .. " parts | killed " .. killed .. " constraints")
end

--=============== MOVEMENT ===============
local function applyDelta(delta)
    -- delta is a CFrame transformation applied to everything
    for p, _ in pairs(State.parts) do
        if p and p.Parent then
            pcall(function() p.CFrame = delta * p.CFrame end)
        end
    end
    -- move seated character with vehicle
    local char = lp.Character
    if char then
        local hum = char:FindFirstChildOfClass("Humanoid")
        if hum and hum.Sit and hum.SeatPart == State.seat then
            local hrp = char:FindFirstChild("HumanoidRootPart")
            if hrp then
                pcall(function() hrp.CFrame = delta * hrp.CFrame end)
            end
        end
    end
end

local function movePrimaryBy(vec)
    local cur = State.primary.CFrame
    local newCF = cur + vec
    local delta = newCF * cur:Inverse()
    applyDelta(delta)
end

local function movePrimaryTo(newCF)
    local cur = State.primary.CFrame
    local delta = newCF * cur:Inverse()
    applyDelta(delta)
end

local function rotatePrimary(rot)
    local cur = State.primary.CFrame
    local delta = cur * rot * cur:Inverse()
    applyDelta(delta)
end

--=============== SCANNER ===============
task.spawn(function()
    while task.wait(0.4) do
        local char = lp.Character
        if char then
            local hum = char:FindFirstChildOfClass("Humanoid")
            if hum and hum.SeatPart and hum.SeatPart:IsA("VehicleSeat") then
                local veh = findVehicle(hum.SeatPart)
                if veh and veh ~= State.vehicle then
                    capture(hum.SeatPart)
                end
            end
        end
    end
end)

--=============== FEATURE LOOPS ===============
RunService.Heartbeat:Connect(function(dt)
    if not State.primary or not State.primary.Parent then return end

    if State.fly then
        local look = cam.CFrame.LookVector
        local right = cam.CFrame.RightVector
        local up = Vector3.new(0, 1, 0)
        local i = State.flyInput
        local dir = look * (i.f - i.b) + right * (i.r - i.l) + up * (i.u - i.d)
        if dir.Magnitude > 0.01 then
            local spd = State.flyPower * FLY_MULT
            movePrimaryBy(dir.Unit * spd * dt)
        end
    end

    if State.myLook then
        local look = cam.CFrame.LookVector
        local pos = State.primary.Position
        local target = CFrame.lookAt(pos, pos + look)
        local cur = State.primary.CFrame
        local alpha = math.min(1, dt * 6)
        local newCF = cur:Lerp(target, alpha)
        movePrimaryTo(newCF)
    end

    if State.spin and not State.vFling then
        local rad = State.spinPower * SPIN_MULT
        rotatePrimary(CFrame.Angles(0, rad * dt, 0))
    end

    if State.vFling then
        if not State.vFlingBase then
            State.vFlingBase = State.primary.CFrame
            State.vFlingAngle = 0
        end
        State.vFlingAngle = State.vFlingAngle + dt * State.vFlingPower * SPIN_MULT
        local base = State.vFlingBase
        local target = CFrame.new(base.Position) * CFrame.Angles(0, State.vFlingAngle, 0) * base.Rotation
        local cur = State.primary.CFrame
        local delta = target * cur:Inverse()
        applyDelta(delta)

        local radius = 15
        for _, p in ipairs(Players:GetPlayers()) do
            if p ~= lp and p.Character then
                local hrp = p.Character:FindFirstChild("HumanoidRootPart")
                if hrp then
                    local diff = hrp.Position - base.Position
                    local dist = diff.Magnitude
                    if dist < radius and dist > 0.1 then
                        local d = diff.Unit
                        hrp.AssemblyLinearVelocity = (d + Vector3.new(0, 0.8, 0)).Unit * 900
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
        if now - State.loopLast >= 1.2 then
            local idx = (State.loopCycle % #State.loopTargets) + 1
            local target = State.loopTargets[idx]
            if target and target.Parent and target.Character then
                local hrp = target.Character:FindFirstChild("HumanoidRootPart")
                if hrp then
                    local diff = hrp.Position - State.primary.Position
                    local dist = diff.Magnitude
                    if dist > 8 then
                        movePrimaryBy(diff.Unit * 250 * dt)
                    else
                        hrp.AssemblyLinearVelocity = Vector3.new(0, 1200, 0)
                        State.loopCycle = State.loopCycle + 1
                        State.loopLast = now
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
    if not State.primary then return end
    if input.UserInputType ~= Enum.UserInputType.MouseButton1
       and input.UserInputType ~= Enum.UserInputType.Touch then return end

    local pos = input.Position
    local unitRay = cam:ScreenPointToRay(pos.X, pos.Y)
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = { lp.Character, State.vehicle }

    local result = Workspace:Raycast(unitRay.Origin, unitRay.Direction * 500, params)
    local char
    if result then
        char = result.Instance:FindFirstAncestorOfClass("Model")
    else
        char = mouse.Target and mouse.Target:FindFirstAncestorOfClass("Model") or nil
    end
    if not char or char == lp.Character then return end
    if not char:FindFirstChildOfClass("Humanoid") then return end
    local hrp = char:FindFirstChild("HumanoidRootPart")
    if not hrp then return end

    local dir = hrp.Position - State.primary.Position
    dir = Vector3.new(dir.X, 0, dir.Z)
    if dir.Magnitude < 0.1 then dir = Vector3.new(1, 0, 0) end
    dir = dir.Unit
    hrp.AssemblyLinearVelocity = dir * 1000 + Vector3.new(0, 600, 0)
end)

--=============== WALK FLING ===============
task.spawn(function()
    while task.wait(0.05) do
        if not State.walkFling then continue end
        local char = lp.Character
        if not char then continue end
        local hrp = char:FindFirstChild("HumanoidRootPart")
        if not hrp then continue end
        local myPos = hrp.Position
        for _, p in ipairs(Players:GetPlayers()) do
            if p ~= lp and p.Character then
                local theirHRP = p.Character:FindFirstChild("HumanoidRootPart")
                if theirHRP then
                    local dist = (theirHRP.Position - myPos).Magnitude
                    if dist < 12 then
                        local dir = (theirHRP.Position - myPos)
                        if dir.Magnitude < 0.1 then dir = Vector3.new(1, 0, 0) end
                        dir = dir.Unit
                        theirHRP.AssemblyLinearVelocity =
                            (dir + Vector3.new(0, 0.5, 0)).Unit * 5000
                    end
                end
            end
        end
    end
end)

--=============== NOCLIP ===============
local function setNoclip(enabled)
    if not State.parts then return end
    for p, _ in pairs(State.parts) do
        if p and p.Parent then
            if enabled then
                pcall(function() p.CanCollide = false end)
                pcall(function() p.CollisionGroup = "Default" end)
            else
                pcall(function() p.CanCollide = State.savedCollide[p] or false end)
                pcall(function()
                    if State.savedCollideGrp[p] then
                        p.CollisionGroup = State.savedCollideGrp[p]
                    end
                end)
            end
        end
    end
end

--=============== ESP ===============
local function clearESP()
    for _, hl in pairs(State.espHLs) do
        if hl and hl.Parent then hl:Destroy() end
    end
    State.espHLs = {}
end

local function refreshESP()
    clearESP()
    if not State.esp then return end
    for _, player in ipairs(State.espTargets) do
        if player and player.Character then
            local hl = Instance.new("Highlight")
            hl.Adornee = player.Character
            hl.FillColor = Color3.fromRGB(255, 60, 80)
            hl.OutlineColor = Color3.fromRGB(255, 200, 80)
            hl.FillTransparency = 0.4
            hl.OutlineTransparency = 0
            hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
            hl.Parent = player.Character
            State.espHLs[player] = hl
        end
    end
end

--=============== UI BUILD ===============
local function buildUI()
    local gui = Instance.new("ScreenGui")
    gui.Name = "CarMenuGui"
    gui.ResetOnSpawn = false
    gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    gui.Parent = lp:WaitForChild("PlayerGui")
    State.gui = gui

    -- adapt scale to viewport
    local vp = cam.ViewportSize
    local baseH = 500
    local baseW = 340
    local scale = math.min(1, vp.Y / (baseH + 20), vp.X / (baseW + 20))
    if scale < 1 then
        local us = Instance.new("UIScale")
        us.Scale = scale
        us.Parent = gui
    end

    local main = make("Frame", {
        Name = "MainFrame",
        Size = UDim2.new(0, baseW, 0, baseH),
        Position = UDim2.new(0.5, -baseW/2, 0.5, -baseH/2),
        BackgroundColor3 = Color3.fromRGB(24, 28, 40),
        BorderSizePixel = 0,
    }, gui)
    State.mainFrame = main
    make("UICorner", {CornerRadius = UDim.new(0, 14)}, main)
    make("UIStroke", {Color = Color3.fromRGB(60, 70, 100), Thickness = 1}, main)

    -- header
    local header = make("Frame", {
        Size = UDim2.new(1, 0, 0, 42),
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
        Font = Enum.Font.GothamBold, TextSize = 15,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, header)
    local closeBtn = make("TextButton", {
        Text = "x", Size = UDim2.new(0, 30, 0, 30),
        Position = UDim2.new(1, -36, 0.5, -15),
        BackgroundColor3 = Color3.fromRGB(60, 66, 90),
        TextColor3 = Color3.fromRGB(240, 240, 250),
        Font = Enum.Font.GothamBold, TextSize = 16,
        BorderSizePixel = 0, Parent = header,
    })
    make("UICorner", {CornerRadius = UDim.new(0, 8)}, closeBtn)
    closeBtn.MouseButton1Click:Connect(function() gui.Enabled = false end)
    makeDraggable(main, header)

    -- status
    local status = make("Frame", {
        Size = UDim2.new(1, -16, 0, 30),
        Position = UDim2.new(0, 8, 0, 46),
        BackgroundColor3 = Color3.fromRGB(20, 24, 34),
        BorderSizePixel = 0,
    }, main)
    make("UICorner", {CornerRadius = UDim.new(0, 6)}, status)
    State.statusLabel = make("TextLabel", {
        Text = "Sit in a car once to capture",
        Size = UDim2.new(1, -12, 1, 0),
        Position = UDim2.new(0, 6, 0, 0),
        BackgroundTransparency = 1,
        TextColor3 = Color3.fromRGB(150, 200, 180),
        Font = Enum.Font.Gotham, TextSize = 11,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
    }, status)

    -- tabs
    local tabBar = make("Frame", {
        Size = UDim2.new(1, 0, 0, 38),
        Position = UDim2.new(0, 0, 0, 80),
        BackgroundColor3 = Color3.fromRGB(20, 24, 34),
        BorderSizePixel = 0,
    }, main)
    local tabScroll = make("ScrollingFrame", {
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundTransparency = 1, BorderSizePixel = 0,
        ScrollBarThickness = 0,
        CanvasSize = UDim2.new(0, 0, 0, 0),
        AutomaticCanvasSize = Enum.AutomaticSize.X,
        ScrollingDirection = Enum.ScrollingDirection.X,
    }, tabBar)
    make("UIListLayout", {
        FillDirection = Enum.FillDirection.Horizontal,
        SortOrder = Enum.SortOrder.LayoutOrder,
        Padding = UDim.new(0, 4),
        VerticalAlignment = Enum.VerticalAlignment.Center,
    }, tabScroll)
    make("UIPadding", {
        PaddingLeft = UDim.new(0, 6), PaddingRight = UDim.new(0, 6),
    }, tabScroll)

    -- content area
    local contentArea = make("Frame", {
        Size = UDim2.new(1, -16, 1, -126),
        Position = UDim2.new(0, 8, 0, 120),
        BackgroundColor3 = Color3.fromRGB(28, 33, 46),
        BorderSizePixel = 0,
    }, main)
    make("UICorner", {CornerRadius = UDim.new(0, 10)}, contentArea)

    local tabBtns = {}
    local contentFrames = {}
    local function showTab(name)
        for n, fr in pairs(contentFrames) do fr.Visible = (n == name) end
        for n, b in pairs(tabBtns) do
            if n == name then
                b.BackgroundColor3 = Color3.fromRGB(70, 190, 140)
                b.TextColor3 = Color3.fromRGB(20, 24, 34)
            else
                b.BackgroundColor3 = Color3.fromRGB(40, 46, 64)
                b.TextColor3 = Color3.fromRGB(220, 220, 230)
            end
        end
    end

    for _, name in ipairs(State.tabOrder) do
        local btn = make("TextButton", {
            Text = name, Size = UDim2.new(0, 72, 0, 28),
            BackgroundColor3 = Color3.fromRGB(40, 46, 64),
            TextColor3 = Color3.fromRGB(220, 220, 230),
            Font = Enum.Font.GothamMedium, TextSize = 12,
            BorderSizePixel = 0, AutoButtonColor = true,
        }, tabScroll)
        make("UICorner", {CornerRadius = UDim.new(0, 8)}, btn)
        btn.MouseButton1Click:Connect(function() showTab(name) end)
        tabBtns[name] = btn

        local frame = make("ScrollingFrame", {
            Size = UDim2.new(1, -12, 1, -12),
            Position = UDim2.new(0, 6, 0, 6),
            BackgroundTransparency = 1, BorderSizePixel = 0,
            ScrollBarThickness = 3,
            ScrollBarImageColor3 = Color3.fromRGB(70, 190, 140),
            CanvasSize = UDim2.new(0, 0, 0, 0),
            AutomaticCanvasSize = Enum.AutomaticSize.Y,
        }, contentArea)
        make("UIListLayout", {
            SortOrder = Enum.SortOrder.LayoutOrder,
            Padding = UDim.new(0, 6),
        }, frame)
        contentFrames[name] = frame
        State.content[name] = frame
    end

    showTab("Fly")
    State.tabs = tabBtns
    State.content = contentFrames
    return gui, main
end

--=============== TAB BUILDERS ===============
local function buildFlyTab(parent)
    makeToggle(parent, "Enable Vehicle Fly", false, function(on)
        State.fly = on
        if on then
            if not State.miniPanel then State.miniPanel = buildMiniPanel() end
            State.miniPanel.Visible = true
        else
            if State.miniPanel then State.miniPanel.Visible = false end
        end
    end)
    makeSlider(parent, "Fly Power", 1, MAX_POWER, 100, function(v)
        State.flyPower = v
    end)
    make("TextLabel", {
        Text = "Sit in vehicle once. Then use mini panel.",
        Size = UDim2.new(1, 0, 0, 36),
        BackgroundColor3 = Color3.fromRGB(38, 44, 60),
        TextColor3 = Color3.fromRGB(150, 160, 180),
        Font = Enum.Font.Gotham, TextSize = 11, TextWrapped = true,
    }, parent)
end

local function buildLookTab(parent)
    makeToggle(parent, "Enable MyLook", false, function(on) State.myLook = on end)
    make("TextLabel", {
        Text = "Vehicle follows your camera direction.",
        Size = UDim2.new(1, 0, 0, 36),
        BackgroundColor3 = Color3.fromRGB(38, 44, 60),
        TextColor3 = Color3.fromRGB(150, 160, 180),
        Font = Enum.Font.Gotham, TextSize = 11, TextWrapped = true,
    }, parent)
end

local function buildNoclipTab(parent)
    makeToggle(parent, "Enable Vehicle Noclip", false, function(on)
        State.noclip = on
        setNoclip(on)
    end)
    make("TextLabel", {
        Text = "Vehicle passes through walls.",
        Size = UDim2.new(1, 0, 0, 36),
        BackgroundColor3 = Color3.fromRGB(38, 44, 60),
        TextColor3 = Color3.fromRGB(150, 160, 180),
        Font = Enum.Font.Gotham, TextSize = 11, TextWrapped = true,
    }, parent)
end

local function buildSpinTab(parent)
    makeToggle(parent, "Enable Vehicle Spin", false, function(on) State.spin = on end)
    makeSlider(parent, "Spin Power", 1, MAX_POWER, 100, function(v) State.spinPower = v end)
end

local function buildFlingTab(parent)
    make("TextLabel", {
        Text = "Vehicle Fling", Size = UDim2.new(1, 0, 0, 24),
        BackgroundTransparency = 1,
        TextColor3 = Color3.fromRGB(120, 200, 170),
        Font = Enum.Font.GothamBold, TextSize = 13,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, parent)
    makeToggle(parent, "Enable Vehicle Fling", false, function(on) State.vFling = on end)
    makeSlider(parent, "Spin Power", 1, MAX_POWER, 100, function(v) State.vFlingPower = v end)

    make("Frame", {
        Size = UDim2.new(1, 0, 0, 1),
        BackgroundColor3 = Color3.fromRGB(60, 70, 90), BorderSizePixel = 0,
    }, parent)

    make("TextLabel", {
        Text = "Click Fling", Size = UDim2.new(1, 0, 0, 24),
        BackgroundTransparency = 1,
        TextColor3 = Color3.fromRGB(120, 200, 170),
        Font = Enum.Font.GothamBold, TextSize = 13,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, parent)
    makeToggle(parent, "Enable Click Fling", false, function(on) State.clickFling = on end)

    make("Frame", {
        Size = UDim2.new(1, 0, 0, 1),
        BackgroundColor3 = Color3.fromRGB(60, 70, 90), BorderSizePixel = 0,
    }, parent)

    make("TextLabel", {
        Text = "Walk Fling", Size = UDim2.new(1, 0, 0, 24),
        BackgroundTransparency = 1,
        TextColor3 = Color3.fromRGB(120, 200, 170),
        Font = Enum.Font.GothamBold, TextSize = 13,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, parent)
    makeToggle(parent, "Enable Walk Fling", false, function(on) State.walkFling = on end)
    make("TextLabel", {
        Text = "Walk near players, they fly. Character-based.",
        Size = UDim2.new(1, 0, 0, 36),
        BackgroundColor3 = Color3.fromRGB(38, 44, 60),
        TextColor3 = Color3.fromRGB(150, 160, 180),
        Font = Enum.Font.Gotham, TextSize = 11, TextWrapped = true,
    }, parent)

    make("Frame", {
        Size = UDim2.new(1, 0, 0, 1),
        BackgroundColor3 = Color3.fromRGB(60, 70, 90), BorderSizePixel = 0,
    }, parent)

    make("TextLabel", {
        Text = "Loop Fling", Size = UDim2.new(1, 0, 0, 24),
        BackgroundTransparency = 1,
        TextColor3 = Color3.fromRGB(120, 200, 170),
        Font = Enum.Font.GothamBold, TextSize = 13,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, parent)
    makeToggle(parent, "Enable Loop Fling", false, function(on)
        State.loopFling = on
        State.loopCycle = 0
        State.loopLast = 0
    end)

    local lf = make("Frame", {
        Size = UDim2.new(1, 0, 0, 160),
        BackgroundColor3 = Color3.fromRGB(32, 38, 52),
        BorderSizePixel = 0,
    }, parent)
    make("UICorner", {CornerRadius = UDim.new(0, 8)}, lf)
    make("TextLabel", {
        Text = "Select Targets",
        Size = UDim2.new(1, -16, 0, 22),
        Position = UDim2.new(0, 8, 0, 4),
        BackgroundTransparency = 1,
        TextColor3 = Color3.fromRGB(180, 190, 210),
        Font = Enum.Font.GothamBold, TextSize = 11,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, lf)
    local scroll = make("ScrollingFrame", {
        Size = UDim2.new(1, -16, 1, -30),
        Position = UDim2.new(0, 8, 0, 26),
        BackgroundTransparency = 1, BorderSizePixel = 0,
        ScrollBarThickness = 2,
        ScrollBarImageColor3 = Color3.fromRGB(70, 190, 140),
        CanvasSize = UDim2.new(0, 0, 0, 0),
        AutomaticCanvasSize = Enum.AutomaticSize.Y,
    }, lf)
    make("UIListLayout", {
        SortOrder = Enum.SortOrder.LayoutOrder,
        Padding = UDim.new(0, 4),
    }, scroll)

    local function refresh()
        for _, c in ipairs(scroll:GetChildren()) do
            if c:IsA("TextButton") then c:Destroy() end
        end
        for _, p in ipairs(Players:GetPlayers()) do
            if p ~= lp then
                local isSel = table.find(State.loopTargets, p) ~= nil
                local btn = make("TextButton", {
                    Text = p.DisplayName .. (isSel and "  [ON]" or ""),
                    Size = UDim2.new(1, 0, 0, 28),
                    BackgroundColor3 = isSel and Color3.fromRGB(70, 190, 140)
                        or Color3.fromRGB(48, 54, 74),
                    TextColor3 = Color3.fromRGB(230, 230, 240),
                    Font = Enum.Font.GothamMedium, TextSize = 12,
                    BorderSizePixel = 0, AutoButtonColor = true,
                }, scroll)
                make("UICorner", {CornerRadius = UDim.new(0, 6)}, btn)
                btn.MouseButton1Click:Connect(function()
                    local idx = table.find(State.loopTargets, p)
                    if idx then table.remove(State.loopTargets, idx)
                    else table.insert(State.loopTargets, p) end
                    refresh()
                end)
            end
        end
    end
    refresh()
    Players.PlayerAdded:Connect(refresh)
    Players.PlayerRemoving:Connect(function(p)
        local idx = table.find(State.loopTargets, p)
        if idx then table.remove(State.loopTargets, idx) end
        refresh()
    end)
end

local function buildESPTab(parent)
    makeToggle(parent, "Enable ESP", false, function(on)
        State.esp = on
        refreshESP()
    end)

    local lf = make("Frame", {
        Size = UDim2.new(1, 0, 0, 200),
        BackgroundColor3 = Color3.fromRGB(32, 38, 52),
        BorderSizePixel = 0,
    }, parent)
    make("UICorner", {CornerRadius = UDim.new(0, 8)}, lf)
    make("TextLabel", {
        Text = "ESP Targets",
        Size = UDim2.new(1, -16, 0, 22),
        Position = UDim2.new(0, 8, 0, 4),
        BackgroundTransparency = 1,
        TextColor3 = Color3.fromRGB(180, 190, 210),
        Font = Enum.Font.GothamBold, TextSize = 11,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, lf)
    local scroll = make("ScrollingFrame", {
        Size = UDim2.new(1, -16, 1, -30),
        Position = UDim2.new(0, 8, 0, 26),
        BackgroundTransparency = 1, BorderSizePixel = 0,
        ScrollBarThickness = 2,
        ScrollBarImageColor3 = Color3.fromRGB(70, 190, 140),
        CanvasSize = UDim2.new(0, 0, 0, 0),
        AutomaticCanvasSize = Enum.AutomaticSize.Y,
    }, lf)
    make("UIListLayout", {
        SortOrder = Enum.SortOrder.LayoutOrder,
        Padding = UDim.new(0, 4),
    }, scroll)

    local function refresh()
        for _, c in ipairs(scroll:GetChildren()) do
            if c:IsA("TextButton") then c:Destroy() end
        end
        for _, p in ipairs(Players:GetPlayers()) do
            if p ~= lp then
                local isSel = table.find(State.espTargets, p) ~= nil
                local btn = make("TextButton", {
                    Text = p.DisplayName .. (isSel and "  [ON]" or ""),
                    Size = UDim2.new(1, 0, 0, 28),
                    BackgroundColor3 = isSel and Color3.fromRGB(70, 190, 140)
                        or Color3.fromRGB(48, 54, 74),
                    TextColor3 = Color3.fromRGB(230, 230, 240),
                    Font = Enum.Font.GothamMedium, TextSize = 12,
                    BorderSizePixel = 0, AutoButtonColor = true,
                }, scroll)
                make("UICorner", {CornerRadius = UDim.new(0, 6)}, btn)
                btn.MouseButton1Click:Connect(function()
                    local idx = table.find(State.espTargets, p)
                    if idx then table.remove(State.espTargets, idx)
                    else table.insert(State.espTargets, p) end
                    refreshESP()
                    refresh()
                end)
            end
        end
    end
    refresh()
    Players.PlayerAdded:Connect(refresh)
    Players.PlayerRemoving:Connect(function(p)
        local idx = table.find(State.espTargets, p)
        if idx then table.remove(State.espTargets, idx) end
        refreshESP()
        refresh()
    end)
end

local function buildSetTab(parent)
    make("TextLabel", {
        Text = "Menu Controls",
        Size = UDim2.new(1, 0, 0, 24),
        BackgroundTransparency = 1,
        TextColor3 = Color3.fromRGB(120, 200, 170),
        Font = Enum.Font.GothamBold, TextSize = 13,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, parent)
    makeButton(parent, "Shutdown (disable all)", UDim2.new(1, 0, 0, 44), function()
        State.fly = false
        State.myLook = false
        State.spin = false
        State.vFling = false
        State.clickFling = false
        State.loopFling = false
        State.walkFling = false
        if State.noclip then setNoclip(false) end
        State.noclip = false
        State.esp = false
        clearESP()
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
    makeButton(parent, "Hide Menu", UDim2.new(1, 0, 0, 44), function()
        if State.gui then State.gui.Enabled = false end
    end)
end

--=============== MINI PANEL ===============
function buildMiniPanel()
    if State.miniPanel then return State.miniPanel end
    local panel = make("Frame", {
        Name = "MiniPanel",
        Size = UDim2.new(0, 200, 0, 240),
        Position = UDim2.new(0, 10, 0, 60),
        BackgroundColor3 = Color3.fromRGB(24, 28, 40),
        BorderSizePixel = 0, Parent = State.gui,
    })
    make("UICorner", {CornerRadius = UDim.new(0, 12)}, panel)
    make("UIStroke", {Color = Color3.fromRGB(60, 70, 100), Thickness = 1}, panel)
    local header = make("Frame", {
        Size = UDim2.new(1, 0, 0, 30),
        BackgroundColor3 = Color3.fromRGB(30, 36, 52),
        BorderSizePixel = 0, Parent = panel,
    })
    make("UICorner", {CornerRadius = UDim.new(0, 12)}, header)
    make("TextLabel", {
        Text = "Fly Controls",
        Size = UDim2.new(1, -40, 1, 0),
        Position = UDim2.new(0, 10, 0, 0),
        BackgroundTransparency = 1,
        TextColor3 = Color3.fromRGB(230, 230, 240),
        Font = Enum.Font.GothamBold, TextSize = 12,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, header)
    local closeX = make("TextButton", {
        Text = "x", Size = UDim2.new(0, 24, 0, 24),
        Position = UDim2.new(1, -28, 0.5, -12),
        BackgroundColor3 = Color3.fromRGB(60, 66, 90),
        TextColor3 = Color3.fromRGB(240, 240, 250),
        Font = Enum.Font.GothamBold, TextSize = 14,
        BorderSizePixel = 0, Parent = header,
    })
    make("UICorner", {CornerRadius = UDim.new(0, 6)}, closeX)
    closeX.MouseButton1Click:Connect(function()
        panel.Visible = false
        State.fly = false
    end)
    makeDraggable(panel, header)

    local grid = make("Frame", {
        Size = UDim2.new(1, -16, 1, -38),
        Position = UDim2.new(0, 8, 0, 34),
        BackgroundTransparency = 1,
    }, panel)

    local bs = UDim2.new(0, 58, 0, 58)
    local function hold(pos, text, key)
        local b = make("TextButton", {
            Text = text, Size = bs, Position = pos,
            BackgroundColor3 = Color3.fromRGB(50, 58, 80),
            TextColor3 = Color3.fromRGB(230, 230, 240),
            Font = Enum.Font.GothamBold, TextSize = 13,
            BorderSizePixel = 0, AutoButtonColor = false,
            Parent = grid,
        })
        make("UICorner", {CornerRadius = UDim.new(0, 10)}, b)
        local function press()
            State.flyInput[key] = 1
            b.BackgroundColor3 = Color3.fromRGB(70, 190, 140)
        end
        local function release()
            State.flyInput[key] = 0
            b.BackgroundColor3 = Color3.fromRGB(50, 58, 80)
        end
        b.InputBegan:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1
               or input.UserInputType == Enum.UserInputType.Touch then press() end
        end)
        b.InputEnded:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1
               or input.UserInputType == Enum.UserInputType.Touch then release() end
        end)
    end
    hold(UDim2.new(0, 0, 0, 0), "UP", "u")
    hold(UDim2.new(0, 64, 0, 0), "FWD", "f")
    hold(UDim2.new(0, 128, 0, 0), "DOWN", "d")
    hold(UDim2.new(0, 0, 0, 64), "LEFT", "l")
    hold(UDim2.new(0, 128, 0, 64), "RIGHT", "r")
    hold(UDim2.new(0, 64, 0, 128), "BACK", "b")
    return panel
end

--=============== BUILD ===============
local gui, main = buildUI()
buildFlyTab(State.content["Fly"])
buildLookTab(State.content["Look"])
buildNoclipTab(State.content["Noclip"])
buildSpinTab(State.content["Spin"])
buildFlingTab(State.content["Fling"])
buildESPTab(State.content["ESP"])
buildSetTab(State.content["Set"])

log("v4 ready - sit in a car once")
