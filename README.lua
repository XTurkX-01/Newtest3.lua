--==================================================================
-- CAR MENU v6
-- karakteride fix + anchored restore + 10 bug fixes + modern luau
--==================================================================

local Players            = game:GetService("Players")
local RunService         = game:GetService("RunService")
local UserInputService   = game:GetService("UserInputService")
local TweenService       = game:GetService("TweenService")
local Workspace          = game:GetService("Workspace")
local PhysicsService     = game:GetService("PhysicsService")

local lp   = Players.LocalPlayer
local cam  = Workspace.CurrentCamera
local mouse = lp:GetMouse()

local MAX_POWER       = 100000
local FLY_MULT        = 0.09
local SPIN_MULT       = 0.008
local FLING_MULT      = 0.08
local LOOP_COOLDOWN   = 0.6
local LOOP_APPROACH   = 300
local LOOP_MIN_DIST   = 8
local FLING_RADIUS    = 15
local FLING_LIFT      = 0.6
local FLING_LIFT_HIGH = 1.2

local RESTORABLE_CLASSES = { Weld=true, WeldConstraint=true, Motor6D=true }

local State = {
    vehicle=nil, seat=nil, primary=nil,
    parts={}, savedCollide={}, savedCollideGrp={}, savedAnchored={},
    savedConstraints={},
    fly=false, flyPower=100,
    myLook=false,
    noclip=false,
    spin=false, spinPower=100,
    vFling=false, vFlingPower=100, vFlingBase=nil, vFlingAngle=0,
    clickFling=false, clickFlingPower=100,
    walkFling=false, walkFlingPower=100,
    loopFling=false, loopTargets={}, loopCycle=0, loopLast=0, loopPower=100,
    esp=false, espTargets={}, espHLs={}, espConns={},
    flyInput={f=0,b=0,l=0,r=0,u=0,d=0},
    gui=nil, mainFrame=nil, miniPanel=nil, toggleBtn=nil, reopenBtn=nil,
    statusLabel=nil, vehicleLabel=nil,
    content={}, tabs={},
    tabOrder={"Fly","Look","Noclip","Spin","Fling","ESP","Set"},
    buildMiniPanel=nil,
}

--=============== UTIL ===============
local function make(class, props, parent)
    local inst = Instance.new(class)
    for k, v in pairs(props) do pcall(function() inst[k] = v end) end
    if parent then inst.Parent = parent end
    return inst
end

local function log(msg)
    print("[CarMenu] " .. tostring(msg))
    if State.statusLabel then
        pcall(function() State.statusLabel.Text = tostring(msg) end)
    end
end

local function isTextInput(inst)
    return inst and (inst:IsA("TextButton") or inst:IsA("TextBox") or inst:IsA("ImageButton"))
end

local function makeDraggable(frame, handle)
    handle = handle or frame
    local dragging, dragStart, startPos
    handle.InputBegan:Connect(function(input)
        if input.UserInputType ~= Enum.UserInputType.MouseButton1
           and input.UserInputType ~= Enum.UserInputType.Touch then return end
        if isTextInput(input.Target) then return end
        dragging = true
        dragStart = input.Position
        startPos = frame.Position
        local c
        c = input.Changed:Connect(function()
            if input.UserInputState == Enum.UserInputState.End then
                dragging = false; c:Disconnect()
            end
        end)
    end)
    UserInputService.InputChanged:Connect(function(input)
        if not dragging then return end
        if input.UserInputType ~= Enum.UserInputType.MouseMovement
           and input.UserInputType ~= Enum.UserInputType.Touch then return end
        local d = input.Position - dragStart
        frame.Position = UDim2.new(
            startPos.X.Scale, startPos.X.Offset + d.X,
            startPos.Y.Scale, startPos.Y.Offset + d.Y)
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
        Text = label, Size = UDim2.new(1, -80, 1, 0),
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
            on = not on; render(); if cb then cb(on) end
        end
    end)
    return row, {get = function() return on end, set = function(v) on = v render() end}
end

--=============== POWER INPUT ===============
local function makePowerInput(parent, label, default, cb)
    local row = make("Frame", {
        Size = UDim2.new(1, 0, 0, 96),
        BackgroundColor3 = Color3.fromRGB(38, 44, 60),
        BorderSizePixel = 0,
    }, parent)
    make("UICorner", {CornerRadius = UDim.new(0, 8)}, row)
    make("TextLabel", {
        Text = label, Size = UDim2.new(1, -16, 0, 20),
        Position = UDim2.new(0, 10, 0, 4),
        BackgroundTransparency = 1,
        TextColor3 = Color3.fromRGB(230, 230, 240),
        Font = Enum.Font.GothamMedium, TextSize = 13,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, row)

    local box = make("TextBox", {
        Text = tostring(default),
        Size = UDim2.new(1, -16, 0, 30),
        Position = UDim2.new(0, 8, 0, 26),
        BackgroundColor3 = Color3.fromRGB(50, 58, 80),
        TextColor3 = Color3.fromRGB(120, 200, 170),
        Font = Enum.Font.GothamBold, TextSize = 15,
        PlaceholderText = "Type value...",
        PlaceholderColor3 = Color3.fromRGB(100, 110, 130),
        ClearTextOnFocus = false,
        BorderSizePixel = 0,
        TextXAlignment = Enum.TextXAlignment.Center,
    }, row)
    make("UICorner", {CornerRadius = UDim.new(0, 6)}, box)

    local value = default
    local function setValue(v)
        local n = tonumber(v)
        if not n then n = value end  -- FIX #8: fallback to current value, not default
        n = math.clamp(n, 1, MAX_POWER)
        value = math.floor(n)
        box.Text = tostring(value)
        if cb then cb(value) end
    end
    setValue(default)

    box.FocusLost:Connect(function() setValue(box.Text) end)

    local presets = {100, 1000, 10000, 100000}
    local names   = {"100", "1K", "10K", "100K"}
    for i = 1, 4 do
        local btn = make("TextButton", {
            Text = names[i],
            Size = UDim2.new(0.25, -4, 0, 26),
            Position = UDim2.new((i - 1) * 0.25, 2, 0, 64),
            BackgroundColor3 = Color3.fromRGB(50, 58, 80),
            TextColor3 = Color3.fromRGB(180, 200, 220),
            Font = Enum.Font.GothamMedium, TextSize = 12,
            BorderSizePixel = 0, AutoButtonColor = true,
        }, row)
        make("UICorner", {CornerRadius = UDim.new(0, 6)}, btn)
        local pv = presets[i]
        btn.MouseButton1Click:Connect(function() setValue(pv) end)
    end

    return row, {get = function() return value end, set = setValue}
end

--=============== VEHICLE CAPTURE ===============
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
            local hasHum  = cur:FindFirstChildWhichIsA("Humanoid")
            if hasSeat and not hasHum then return cur end
        end
        cur = cur.Parent
    end
    return nil
end

-- karakteride fix: never kill welds touching the character
local function involvesCharacter(constraint)
    local char = lp.Character
    if not char then return false end
    local p0, p1 = constraint.Part0, constraint.Part1
    if p0 and p0:IsDescendantOf(char) then return true end
    if p1 and p1:IsDescendantOf(char) then return true end
    return false
end

local function snapshotConstraint(c)
    local data = { class = c.ClassName, name = c.Name, parent = c.Parent, props = {} }
    for _, prop in ipairs({"Part0","Part1","C0","C1","Enabled"}) do
        local ok, v = pcall(function() return c[prop] end)
        if ok and v ~= nil then data.props[prop] = v end
    end
    return data
end

local function restoreConstraint(data)
    if not data.parent or not data.parent.Parent then return end
    pcall(function()
        local inst = Instance.new(data.class)
        inst.Name = data.name
        for k, v in pairs(data.props) do
            pcall(function() inst[k] = v end)
        end
        inst.Parent = data.parent
    end)
end

local CONSTRAINT_CLASSES = {
    Weld=true, WeldConstraint=true, Motor6D=true, Motor=true,
    SpringConstraint=true, CylindricalConstraint=true, HingeConstraint=true,
    BallSocketConstraint=true, PrismaticConstraint=true, RopeConstraint=true,
    BodyGyro=true, BodyVelocity=true, BodyPosition=true, BodyForce=true,
    BodyAngularVelocity=true, BodyThrust=true,
    AlignPosition=true, AlignOrientation=true,
    LinearVelocity=true, AngularVelocity=true, VectorForce=true, Torque=true,
}

local function killConstraints(model)
    local list = {}
    for _, d in ipairs(model:GetDescendants()) do
        if CONSTRAINT_CLASSES[d.ClassName] then
            if involvesCharacter(d) then continue end  -- karakteride fix
            if RESTORABLE_CLASSES[d.ClassName] then
                table.insert(State.savedConstraints, snapshotConstraint(d))
            end
            table.insert(list, d)
        end
    end
    for _, d in ipairs(list) do pcall(function() d:Destroy() end) end
    return #list
end

local function restoreVehicle()
    -- karakteride: character stays welded to seat; nothing to unweld.
    -- The character seat weld is a Roblox-managed Weld; leave it.
    if State.vehicle then
        for p, orig in pairs(State.savedCollide) do
            if p and p.Parent then
                pcall(function() p.CanCollide = orig end)
            end
        end
        for p, grp in pairs(State.savedCollideGrp) do
            if p and p.Parent and grp then
                pcall(function() p.CollisionGroup = grp end)
            end
        end
        for p, anc in pairs(State.savedAnchored) do
            if p and p.Parent then
                pcall(function() p.Anchored = anc end)   -- FIX #6: restore anchored
            end
        end
    end
    for _, data in ipairs(State.savedConstraints) do
        restoreConstraint(data)
    end
    State.savedConstraints = {}
    State.parts = {}
    State.savedCollide = {}
    State.savedCollideGrp = {}
    State.savedAnchored = {}
    State.vehicle = nil
    State.primary = nil
    State.seat = nil
end

local function capture(seat)
    if not seat or not seat.Parent then return end
    local veh = findVehicle(seat)
    if not veh then log("No vehicle found.") return end
    local parts = collectParts(veh)
    if #parts == 0 then log("No parts.") return end
    local primary = pickPrimary(veh, parts)
    if not primary then log("No primary.") return end

    if State.vehicle and State.vehicle ~= veh then
        restoreVehicle()
    end

    killConstraints(veh)

    State.parts = {}
    State.savedCollide = {}
    State.savedCollideGrp = {}
    State.savedAnchored = {}
    local pcf = primary.CFrame
    for _, p in ipairs(parts) do
        State.parts[p] = pcf:ToObjectSpace(p.CFrame)
        State.savedCollide[p] = p.CanCollide
        pcall(function() State.savedCollideGrp[p] = p.CollisionGroup end)
        State.savedAnchored[p] = p.Anchored
        p.Anchored = true
    end

    State.vehicle = veh
    State.seat = seat
    State.primary = primary
    State.vFlingBase = nil
    State.vFlingAngle = 0

    log("Captured: " .. veh.Name .. " | " .. #parts .. " parts")
    if State.vehicleLabel then
        pcall(function()
            State.vehicleLabel.Text = "Vehicle: " .. veh.Name .. " (" .. #parts .. " parts)"
        end)
    end
end

--=============== MOVEMENT ===============
local function isCharacterSeated()
    local char = lp.Character
    if not char then return false end
    local hum = char:FindFirstChildOfClass("Humanoid")
    return hum and hum.Sit
end

local function applyDelta(delta)
    for p, _ in pairs(State.parts) do
        if p and p.Parent then
            pcall(function() p.CFrame = delta * p.CFrame end)
        end
    end
    -- karakteride: if seated, SeatWeld handles HRP follow. only move if unseated.
    if not isCharacterSeated() then
        local char = lp.Character
        if char then
            local hrp = char:FindFirstChild("HumanoidRootPart")
            if hrp then
                pcall(function() hrp.CFrame = delta * hrp.CFrame end)
            end
        end
    end
end

local function movePrimaryBy(vec)
    if not State.primary then return end
    local cur = State.primary.CFrame
    local newCF = cur + vec
    applyDelta(newCF * cur:Inverse())
end

local function movePrimaryTo(newCF)
    if not State.primary then return end
    local cur = State.primary.CFrame
    applyDelta(newCF * cur:Inverse())
end

local function rotatePrimary(rot)
    if not State.primary then return end
    local cur = State.primary.CFrame
    applyDelta(cur * rot * cur:Inverse())
end

--=============== FLING HELPER ===============
local function flingChar(char, sourcePos, power)
    if not char then return end
    local hrp = char:FindFirstChild("HumanoidRootPart")
    if not hrp then return end

    local diff  = hrp.Position - sourcePos
    local horiz = Vector3.new(diff.X, 0, diff.Z)
    local dir
    if horiz.Magnitude > 0.1 then
        dir = horiz.Unit
    else
        local look = hrp.CFrame.LookVector
        dir = Vector3.new(look.X, 0, look.Z)
        if dir.Magnitude < 0.1 then dir = Vector3.new(1, 0, 0) end
        dir = dir.Unit
    end

    local lift = diff.Y > 10 and FLING_LIFT_HIGH or FLING_LIFT  -- FIX #3
    local finalDir = (dir + Vector3.new(0, lift, 0)).Unit
    local spd = power * FLING_MULT

    for _, c in ipairs(hrp:GetChildren()) do
        if c:IsA("BodyVelocity") or c:IsA("BodyAngularVelocity") then
            pcall(function() c:Destroy() end)
        end
    end

    local bv = Instance.new("BodyVelocity")
    bv.MaxForce = Vector3.new(math.huge, math.huge, math.huge)
    bv.Velocity = finalDir * spd
    bv.Parent = hrp

    pcall(function() hrp.AssemblyLinearVelocity = finalDir * spd end)
    pcall(function() hrp.Velocity = finalDir * spd end)

    task.delay(0.15, function()
        if bv and bv.Parent then pcall(function() bv:Destroy() end) end
    end)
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
        local look  = cam.CFrame.LookVector
        local right = cam.CFrame.RightVector
        local up    = Vector3.new(0, 1, 0)
        local i = State.flyInput
        local dir = look * (i.f - i.b) + right * (i.r - i.l) + up * (i.u - i.d)
        if dir.Magnitude > 0.01 then
            local spd = State.flyPower * FLY_MULT
            movePrimaryBy(dir.Unit * spd * dt)
        end
    end

    if State.myLook then
        local look = cam.CFrame.LookVector
        local pos  = State.primary.Position
        local target = CFrame.lookAt(pos, pos + look)
        local cur = State.primary.CFrame
        local alpha = math.min(1, dt * 7)
        movePrimaryTo(cur:Lerp(target, alpha))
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
        State.vFlingAngle += dt * State.vFlingPower * SPIN_MULT
        local base = State.vFlingBase
        local target = CFrame.new(base.Position)
            * CFrame.Angles(0, State.vFlingAngle, 0) * base.Rotation
        local cur = State.primary.CFrame
        applyDelta(target * cur:Inverse())

        for _, p in ipairs(Players:GetPlayers()) do
            if p ~= lp and p.Character then
                local hrp = p.Character:FindFirstChild("HumanoidRootPart")
                if hrp then
                    local diff = hrp.Position - base.Position
                    local dist = diff.Magnitude
                    if dist < FLING_RADIUS and dist > 0.1 then
                        flingChar(p.Character, base.Position, State.vFlingPower)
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
        if now - State.loopLast >= LOOP_COOLDOWN then
            local idx = (State.loopCycle % #State.loopTargets) + 1
            local target = State.loopTargets[idx]
            if target and target.Parent and target.Character then
                local hrp = target.Character:FindFirstChild("HumanoidRootPart")
                if hrp then
                    if hrp.AssemblyLinearVelocity.Y < 8 then
                        local diff = hrp.Position - State.primary.Position
                        local dist = diff.Magnitude
                        if dist > LOOP_MIN_DIST then
                            movePrimaryBy(diff.Unit * LOOP_APPROACH * dt)
                        else
                            flingChar(target.Character, State.primary.Position, State.loopPower)
                            State.loopCycle += 1
                            State.loopLast = now
                        end
                    else
                        State.loopCycle += 1
                        State.loopLast = now   -- FIX #2: update on airborne skip
                    end
                else
                    State.loopCycle += 1
                    State.loopLast = now
                end
            else
                State.loopCycle += 1
                State.loopLast = now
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

    flingChar(char, State.primary.Position, State.clickFlingPower)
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
                    if (theirHRP.Position - myPos).Magnitude < 14 then
                        flingChar(p.Character, myPos, State.walkFlingPower)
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
            hl.Adornee          = player.Character
            hl.FillColor        = Color3.fromRGB(255, 60, 80)
            hl.OutlineColor     = Color3.fromRGB(255, 200, 80)
            hl.FillTransparency = 0.35
            hl.OutlineTransparency = 0
            hl.DepthMode        = Enum.HighlightDepthMode.AlwaysOnTop
            hl.Parent           = player.Character
            State.espHLs[player] = hl
        end
    end
end

local function ensureESPConn(player)
    if State.espConns[player] then return end
    State.espConns[player] = player.CharacterAdded:Connect(function()
        if State.esp and table.find(State.espTargets, player) then
            task.wait(0.1)
            refreshESP()
        end
    end)
end

--=============== UI ===============
local function buildUI()
    local gui = Instance.new("ScreenGui")
    gui.Name = "CarMenuGui"
    gui.ResetOnSpawn = false
    gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    gui.Parent = lp:WaitForChild("PlayerGui")
    State.gui = gui

    local baseW, baseH = 340, 470
    local vp = cam.ViewportSize
    local scale = math.min(1, vp.Y / (baseH + 20), vp.X / (baseW + 20))
    if scale < 1 then
        local us = Instance.new("UIScale"); us.Scale = scale; us.Parent = gui
    end

    local main = make("Frame", {
        Name = "MainFrame",
        Size = UDim2.new(0, baseW, 0, baseH),
        Position = UDim2.new(0.5, -baseW/2, 0.5, -baseH/2),
        BackgroundColor3 = Color3.fromRGB(22, 26, 38),
        BorderSizePixel = 0,
    }, gui)
    State.mainFrame = main
    make("UICorner", {CornerRadius = UDim.new(0, 14)}, main)
    make("UIStroke", {Color = Color3.fromRGB(65, 75, 105), Thickness = 1}, main)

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
    make("Frame", {
        Size = UDim2.new(0, 4, 0, 20),
        Position = UDim2.new(0, 10, 0.5, -10),
        BackgroundColor3 = Color3.fromRGB(70, 190, 140),
        BorderSizePixel = 0,
    }, header)
    make("TextLabel", {
        Text = "Car Menu",
        Size = UDim2.new(1, -80, 1, 0),
        Position = UDim2.new(0, 22, 0, 0),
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

    local infoBar = make("Frame", {
        Size = UDim2.new(1, -16, 0, 40),
        Position = UDim2.new(0, 8, 0, 46),
        BackgroundColor3 = Color3.fromRGB(20, 24, 34),
        BorderSizePixel = 0,
    }, main)
    make("UICorner", {CornerRadius = UDim.new(0, 8)}, infoBar)
    State.vehicleLabel = make("TextLabel", {
        Text = "Vehicle: None - sit in a car",
        Size = UDim2.new(1, -12, 0, 18),
        Position = UDim2.new(0, 6, 0, 2),
        BackgroundTransparency = 1,
        TextColor3 = Color3.fromRGB(150, 220, 180),
        Font = Enum.Font.GothamBold, TextSize = 11,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
    }, infoBar)
    State.statusLabel = make("TextLabel", {
        Text = "Ready",
        Size = UDim2.new(1, -12, 0, 16),
        Position = UDim2.new(0, 6, 0, 20),
        BackgroundTransparency = 1,
        TextColor3 = Color3.fromRGB(140, 150, 170),
        Font = Enum.Font.Gotham, TextSize = 10,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
    }, infoBar)

    local tabBar = make("Frame", {
        Size = UDim2.new(1, 0, 0, 38),
        Position = UDim2.new(0, 0, 0, 90),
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

    local contentArea = make("Frame", {
        Size = UDim2.new(1, -16, 1, -136),
        Position = UDim2.new(0, 8, 0, 130),
        BackgroundColor3 = Color3.fromRGB(28, 33, 46),
        BorderSizePixel = 0,
    }, main)
    make("UICorner", {CornerRadius = UDim.new(0, 10)}, contentArea)

    local tabBtns, contentFrames = {}, {}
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
            Text = name, Size = UDim2.new(0, 68, 0, 28),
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
    end
    showTab("Fly")
    State.tabs = tabBtns
    State.content = contentFrames

    local tb = make("TextButton", {
        Text = "CM",
        Size = UDim2.new(0, 44, 0, 44),
        Position = UDim2.new(1, -56, 0, 12),
        BackgroundColor3 = Color3.fromRGB(70, 190, 140),
        TextColor3 = Color3.fromRGB(20, 24, 34),
        Font = Enum.Font.GothamBold, TextSize = 14,
        BorderSizePixel = 0, Parent = gui,
    })
    make("UICorner", {CornerRadius = UDim.new(0, 22)}, tb)
    tb.MouseButton1Click:Connect(function()
        main.Visible = not main.Visible
    end)
    makeDraggable(tb)
    State.toggleBtn = tb
    return gui, main
end

--=============== TAB BUILDERS ===============
local function buildFlyTab(parent)
    makeToggle(parent, "Enable Vehicle Fly", false, function(on)
        State.fly = on
        if on then
            if not State.miniPanel and State.buildMiniPanel then
                State.miniPanel = State.buildMiniPanel()
            end
            if State.miniPanel then State.miniPanel.Visible = true end
        else
            if State.miniPanel then State.miniPanel.Visible = false end
        end
    end)
    makePowerInput(parent, "Fly Power", 100, function(v) State.flyPower = v end)
    make("TextLabel", {
        Text = "Sit in vehicle once. Use mini panel to fly.",
        Size = UDim2.new(1, 0, 0, 34),
        BackgroundColor3 = Color3.fromRGB(38, 44, 60),
        TextColor3 = Color3.fromRGB(150, 160, 180),
        Font = Enum.Font.Gotham, TextSize = 11, TextWrapped = true,
    }, parent)
end

local function buildLookTab(parent)
    makeToggle(parent, "Enable MyLook", false, function(on) State.myLook = on end)
    make("TextLabel", {
        Text = "Vehicle follows your camera direction smoothly.",
        Size = UDim2.new(1, 0, 0, 40),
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
        Text = "Vehicle passes through walls and obstacles.",
        Size = UDim2.new(1, 0, 0, 40),
        BackgroundColor3 = Color3.fromRGB(38, 44, 60),
        TextColor3 = Color3.fromRGB(150, 160, 180),
        Font = Enum.Font.Gotham, TextSize = 11, TextWrapped = true,
    }, parent)
end

local function buildSpinTab(parent)
    makeToggle(parent, "Enable Vehicle Spin", false, function(on) State.spin = on end)
    makePowerInput(parent, "Spin Power", 100, function(v) State.spinPower = v end)
end

local function buildFlingTab(parent)
    local function sectionHeader(text)
        make("TextLabel", {
            Text = text, Size = UDim2.new(1, 0, 0, 22),
            BackgroundTransparency = 1,
            TextColor3 = Color3.fromRGB(120, 200, 170),
            Font = Enum.Font.GothamBold, TextSize = 13,
            TextXAlignment = Enum.TextXAlignment.Left,
        }, parent)
    end
    local function divider()
        make("Frame", {
            Size = UDim2.new(1, 0, 0, 1),
            BackgroundColor3 = Color3.fromRGB(60, 70, 90), BorderSizePixel = 0,
        }, parent)
    end

    sectionHeader("Vehicle Fling")
    makeToggle(parent, "Enable Vehicle Fling", false, function(on) State.vFling = on end)
    makePowerInput(parent, "Fling Spin Power", 100, function(v) State.vFlingPower = v end)
    divider()

    sectionHeader("Click Fling")
    makeToggle(parent, "Enable Click Fling", false, function(on) State.clickFling = on end)
    makePowerInput(parent, "Click Fling Power", 100, function(v) State.clickFlingPower = v end)
    divider()

    sectionHeader("Walk Fling")
    makeToggle(parent, "Enable Walk Fling", false, function(on) State.walkFling = on end)
    makePowerInput(parent, "Walk Fling Power", 100, function(v) State.walkFlingPower = v end)
    divider()

    sectionHeader("Loop Fling")
    makeToggle(parent, "Enable Loop Fling", false, function(on)
        State.loopFling = on
        State.loopCycle = 0
        State.loopLast = 0
    end)
    makePowerInput(parent, "Loop Fling Power", 100, function(v) State.loopPower = v end)

    local lf = make("Frame", {
        Size = UDim2.new(1, 0, 0, 140),
        BackgroundColor3 = Color3.fromRGB(32, 38, 52),
        BorderSizePixel = 0,
    }, parent)
    make("UICorner", {CornerRadius = UDim.new(0, 8)}, lf)
    make("TextLabel", {
        Text = "Select Targets", Size = UDim2.new(1, -16, 0, 22),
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
                    Size = UDim2.new(1, 0, 0, 26),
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
        Text = "ESP Targets", Size = UDim2.new(1, -16, 0, 22),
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
                ensureESPConn(p)                       -- FIX #7
                local isSel = table.find(State.espTargets, p) ~= nil
                local btn = make("TextButton", {
                    Text = p.DisplayName .. (isSel and "  [ON]" or ""),
                    Size = UDim2.new(1, 0, 0, 26),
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
        if State.espConns[p] then
            State.espConns[p]:Disconnect()
            State.espConns[p] = nil
        end
        refreshESP()
        refresh()
    end)
end

local function buildSetTab(parent)
    make("TextLabel", {
        Text = "Menu Controls", Size = UDim2.new(1, 0, 0, 22),
        BackgroundTransparency = 1,
        TextColor3 = Color3.fromRGB(120, 200, 170),
        Font = Enum.Font.GothamBold, TextSize = 13,
        TextXAlignment = Enum.TextXAlignment.Left,
    }, parent)
    makeButton(parent, "Shutdown (disable all)", UDim2.new(1, 0, 0, 42), function()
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
        -- FIX #10: reopen button parented to PlayerGui, not gui
        if not State.reopenBtn then
            local rb = make("TextButton", {
                Text = "Car Menu",
                Size = UDim2.new(0, 90, 0, 36),
                Position = UDim2.new(0, 12, 0, 12),
                BackgroundColor3 = Color3.fromRGB(70, 190, 140),
                TextColor3 = Color3.fromRGB(20, 24, 34),
                Font = Enum.Font.GothamBold, TextSize = 13,
                BorderSizePixel = 0, Parent = lp:WaitForChild("PlayerGui"),
            })
            make("UICorner", {CornerRadius = UDim.new(0, 8)}, rb)
            rb.MouseButton1Click:Connect(function()
                if State.gui then State.gui.Enabled = true end
            end)
            State.reopenBtn = rb
        end
        State.reopenBtn.Visible = true
    end, Color3.fromRGB(180, 60, 70))
    makeButton(parent, "Hide Menu", UDim2.new(1, 0, 0, 42), function()
        if State.gui then State.gui.Enabled = false end
    end)
    makeButton(parent, "Restore Vehicle", UDim2.new(1, 0, 0, 42), function()
        restoreVehicle()
        log("Vehicle restored. Sit in one to re-capture.")
        if State.vehicleLabel then
            pcall(function() State.vehicleLabel.Text = "Vehicle: None" end)
        end
    end)
end

--=============== MINI PANEL (hoisted via State.buildMiniPanel) ===============
local function buildMiniPanel()
    if State.miniPanel then return State.miniPanel end
    local panel = make("Frame", {
        Name = "MiniPanel",
        Size = UDim2.new(0, 200, 0, 240),
        Position = UDim2.new(0, 10, 0, 60),
        BackgroundColor3 = Color3.fromRGB(22, 26, 38),
        BorderSizePixel = 0, Parent = State.gui,
    })
    make("UICorner", {CornerRadius = UDim.new(0, 12)}, panel)
    make("UIStroke", {Color = Color3.fromRGB(65, 75, 105), Thickness = 1}, panel)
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
    hold(UDim2.new(0, 0,   0, 0),   "UP",    "u")
    hold(UDim2.new(0, 64,  0, 0),   "FWD",   "f")
    hold(UDim2.new(0, 128, 0, 0),   "DOWN",  "d")
    hold(UDim2.new(0, 0,   0, 64),  "LEFT",  "l")
    hold(UDim2.new(0, 128, 0, 64),  "RIGHT", "r")
    hold(UDim2.new(0, 64,  0, 128), "BACK",  "b")
    return panel
end
State.buildMiniPanel = buildMiniPanel  -- FIX #1: hoist reference

--=============== BUILD ===============
local gui, main = buildUI()
buildFlyTab(State.content["Fly"])
buildLookTab(State.content["Look"])
buildNoclipTab(State.content["Noclip"])
buildSpinTab(State.content["Spin"])
buildFlingTab(State.content["Fling"])
buildESPTab(State.content["ESP"])
buildSetTab(State.content["Set"])

log("v6 ready")
