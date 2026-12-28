--==================================================================
-- CAR MENU v8
-- 73 bulgu düzeltildi
--==================================================================
-- [AF] Re-execution sentinel
if _G.CarMenuLoaded and _G.CarMenuCleanup then
    pcall(_G.CarMenuCleanup)
end
_G.CarMenuLoaded = true

local Players          = game:GetService("Players")
local RunService       = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local TweenService     = game:GetService("TweenService")
local Workspace        = game:GetService("Workspace")
-- [CF] PhysicsService kaldırıldı — kullanılmıyor

local lp  = Players.LocalPlayer
local cam = Workspace.CurrentCamera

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
local WALK_RADIUS     = 12
local BV_LIFETIME     = 0.2
local SCAN_INTERVAL   = 0.25
local MAX_DT          = 0.1     -- [BG] dt clamp
local MAX_FORCE       = 1e7     -- [AI] math.huge yerine

-- [CS] Genişletilmiş restore listesi
local RESTORABLE_CLASSES = {
    Weld=true, WeldConstraint=true, Motor6D=true, Motor=true,
    BodyVelocity=true, BodyGyro=true, BodyPosition=true,
    BodyForce=true, BodyThrust=true, BodyAngularVelocity=true,
    SpringConstraint=true, HingeConstraint=true, PrismaticConstraint=true,
    CylindricalConstraint=true, BallSocketConstraint=true, RopeConstraint=true,
}

local CONSTRAINT_PROPS = {
    Weld = {"Part0","Part1","C0","C1"},
    WeldConstraint = {"Part0","Part1"},
    Motor6D = {"Part0","Part1","C0","C1","Transform"},
    Motor = {"Part0","Part1","C0","C1"},
    BodyVelocity = {"Velocity","MaxForce","P"},
    BodyGyro = {"CFrame","MaxTorque","P","D"},
    BodyPosition = {"Position","MaxForce","P","D"},
    BodyForce = {"Force"},
    BodyThrust = {"Force","Location"},
    BodyAngularVelocity = {"AngularVelocity","MaxTorque","P"},
    SpringConstraint = {"Attachment0","Attachment1","Stiffness","Damping"},
    HingeConstraint = {"Attachment0","Attachment1","Enabled"},
    PrismaticConstraint = {"Attachment0","Attachment1","Enabled"},
    CylindricalConstraint = {"Attachment0","Attachment1","Enabled"},
    BallSocketConstraint = {"Attachment0","Attachment1","Enabled"},
    RopeConstraint = {"Attachment0","Attachment1","Length"},
}

local CONSTRAINT_CLASSES = {
    Weld=true, WeldConstraint=true, Motor6D=true, Motor=true,
    SpringConstraint=true, CylindricalConstraint=true, HingeConstraint=true,
    BallSocketConstraint=true, PrismaticConstraint=true, RopeConstraint=true,
    BodyGyro=true, BodyVelocity=true, BodyPosition=true, BodyForce=true,
    BodyAngularVelocity=true, BodyThrust=true,
    AlignPosition=true, AlignOrientation=true,
    LinearVelocity=true, AngularVelocity=true, VectorForce=true, Torque=true,
}

local PRESETS_SMALL = {100, 1000, 10000, 100000}
local PRESETS_BIG   = {1000, 10000, 50000, 100000}

local State = {
    vehicle=nil, seat=nil, primary=nil,
    parts={}, savedCollide={}, savedCollideGrp={}, savedAnchored={},
    savedConstraints={},              -- [W] per-vehicle, restore'da temizlenir
    savedCharCollide=nil,             -- [CA/CQ] karakter noclip
    fly=false, flyPower=100,
    myLook=false,
    noclip=false,
    spin=false, spinPower=100,
    vFling=false, vFlingPower=100, vFlingBase=nil, vFlingAngle=0,
    clickFling=false, clickFlingPower=50000,
    walkFling=false, walkFlingPower=50000,
    loopFling=false, loopTargets={}, loopCycle=0, loopLast=0, loopPower=50000,
    esp=false, espTargets={}, espHLs={}, espConns={},
    flyInput={f=0,b=0,l=0,r=0,u=0,d=0},
    gui=nil, mainFrame=nil, miniPanel=nil, toggleBtn=nil, reopenBtn=nil,
    statusLabel=nil, vehicleLabel=nil,
    content={}, tabs={},
    tabOrder={"Fly","Look","Noclip","Spin","Fling","ESP","Set"},
    -- [AF] sentinel state
    running=true, conns={},
    -- [A/B/C] toggle refs
    toggles={},
    -- [BD] restore suppression
    suppressCapture=false,
    -- [CE] capture race guard
    capturing=false,
    -- [AQ] log cache
    lastLog=nil,
}

--=============== UTIL ===============
local function make(class, props, parent)
    local inst = Instance.new(class)
    for k, v in pairs(props) do pcall(function() inst[k] = v end) end
    if parent then inst.Parent = parent end
    return inst
end

-- [AQ] log sadece chat'e yazar, status'u updateStatus yönetir
local function log(msg)
    print("[CarMenu] " .. tostring(msg))
    State.lastLog = tostring(msg)
end

-- [AR] status overflow için kısaltma
local function updateStatus()
    if not State.statusLabel or not State.statusLabel.Parent then return end
    local a = {}
    if State.fly       then table.insert(a, "Fly")       end
    if State.myLook    then table.insert(a, "Look")      end
    if State.noclip    then table.insert(a, "Noclip")    end
    if State.spin      then table.insert(a, "Spin")      end
    if State.vFling    then table.insert(a, "VFling")    end
    if State.clickFling then table.insert(a, "ClickFling") end
    if State.walkFling then table.insert(a, "WalkFling") end
    if State.loopFling then table.insert(a, "LoopFling") end
    if State.esp       then table.insert(a, "ESP")       end
    local text
    if #a == 0 then
        text = "Ready"
    elseif #a <= 4 then
        text = "Active: " .. table.concat(a, ", ")
    else
        text = "Active: " .. #a .. " features"
    end
    pcall(function() State.statusLabel.Text = text end)
end
State.updateStatus = updateStatus

local function isButtonOrInput(inst, handle)
    if not inst then return false end
    if handle and inst == handle then return false end  -- [CM drag fix] handle exception
    return inst:IsA("TextButton") or inst:IsA("TextBox") or inst:IsA("ImageButton")
end

local function makeDraggable(frame, handle)
    handle = handle or frame
    local dragging, dragStart, startPos
    handle.InputBegan:Connect(function(input)
        if input.UserInputType ~= Enum.UserInputType.MouseButton1
           and input.UserInputType ~= Enum.UserInputType.Touch then return end
        if isButtonOrInput(input.Target, handle) then return end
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
        local newPos = UDim2.new(
            startPos.X.Scale, startPos.X.Offset + d.X,
            startPos.Y.Scale, startPos.Y.Offset + d.Y)
        -- [S] viewport clamp
        local vp = cam.ViewportSize
        local absX = math.clamp(frame.AbsolutePosition.X + d.X, -frame.AbsoluteSize.X + 40, vp.X - 40)
        local absY = math.clamp(frame.AbsolutePosition.Y + d.Y, 0, vp.Y - 40)
        frame.Position = UDim2.fromOffset(absX, absY)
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

-- [A/B/C] toggle with name registration for sync
local function makeToggle(parent, label, default, cb, name)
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
    local toggle = {
        get = function() return on end,
        set = function(v)
            if on == v then return end  -- no-op
            on = v; render()
            if cb then pcall(cb, on) end  -- [G] pcall
            updateStatus()
        end
    }
    track.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1
           or input.UserInputType == Enum.UserInputType.Touch then
            on = not on; render()
            if cb then pcall(cb, on) end
            updateStatus()
        end
    end)
    if name then State.toggles[name] = toggle end
    return row, toggle
end

--=============== POWER INPUT ===============
local function makePowerInput(parent, label, default, cb, presets)
    presets = presets or PRESETS_SMALL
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
        if not n then n = value end  -- [8] fallback to current
        n = math.clamp(n, 1, MAX_POWER)
        value = math.floor(n)
        box.Text = tostring(value)
        if cb then pcall(cb, value) end
    end
    setValue(default)

    -- [AZ] visual feedback for garbage input
    box.FocusLost:Connect(function()
        local n = tonumber(box.Text)
        if not n then
            TweenService:Create(box, TweenInfo.new(0.15),
                {BackgroundColor3 = Color3.fromRGB(80, 40, 40)}):Play()
            task.delay(0.25, function()
                if box and box.Parent then
                    TweenService:Create(box, TweenInfo.new(0.15),
                        {BackgroundColor3 = Color3.fromRGB(50, 58, 80)}):Play()
                end
            end)
            setValue(value)
            return
        end
        setValue(n)
    end)

    local names = {"1K", "10K", "50K", "100K"}
    if presets == PRESETS_SMALL then
        names = {"100", "1K", "10K", "100K"}
    end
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
-- [AK/BC] isCharacterSeated - SeatPart + Sit
local function isCharacterSeated()
    local char = lp.Character
    if not char then return false end
    local hum = char:FindFirstChildOfClass("Humanoid")
    return hum and hum.SeatPart ~= nil
end

local function collectParts(model)
    local ps = {}
    local myChar = lp.Character
    for _, d in ipairs(model:GetDescendants()) do
        if d:IsA("BasePart") then
            if not (myChar and d:IsDescendantOf(myChar)) then
                table.insert(ps, d)
            end
        end
    end
    return ps
end

-- [CP] pickPrimary uses Hum.SeatPart first
local function pickPrimary(model, parts)
    if model.PrimaryPart and model.PrimaryPart:IsA("BasePart") then
        return model.PrimaryPart
    end
    local char = lp.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if hum and hum.SeatPart then
        return hum.SeatPart
    end
    for _, p in ipairs(parts) do
        if p:IsA("VehicleSeat") then return p end
    end
    for _, p in ipairs(parts) do
        if p:IsA("Seat") then return p end
    end
    table.sort(parts, function(a, b) return a.Size.Magnitude > b.Size.Magnitude end)
    return parts[1]
end

-- [AL] findVehicle: Model only, no folder
local function findVehicle(seat)
    if not seat then return nil end
    local cur = seat.Parent
    while cur and cur ~= Workspace do
        if cur:IsA("Model") then
            if Players:GetPlayerFromCharacter(cur) then
                return nil
            end
            local partCount = 0
            for _, d in ipairs(cur:GetDescendants()) do
                if d:IsA("BasePart") then
                    partCount += 1
                    if partCount >= 2 then return cur end
                end
            end
        end
        cur = cur.Parent
    end
    return nil
end

-- [CM] Driver check
local function isDriverOf(seat)
    if not seat then return false end
    local char = lp.Character
    if not char then return false end
    local hum = char:FindFirstChildOfClass("Humanoid")
    if not hum then return false end
    return seat.Occupant == hum
end

local function involvesAnyCharacter(constraint)
    local p0, p1 = constraint.Part0, constraint.Part1
    if p0 then
        for _, pl in ipairs(Players:GetPlayers()) do
            if pl.Character and p0:IsDescendantOf(pl.Character) then return true end
        end
    end
    if p1 then
        for _, pl in ipairs(Players:GetPlayers()) do
            if pl.Character and p1:IsDescendantOf(pl.Character) then return true end
        end
    end
    return false
end

local function snapshotConstraint(c)
    local data = { class = c.ClassName, name = c.Name, parent = c.Parent, props = {} }
    local propList = CONSTRAINT_PROPS[c.ClassName] or {"Part0","Part1","C0","C1"}
    for _, prop in ipairs(propList) do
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

local function killConstraints(model)
    local list = {}
    for _, d in ipairs(model:GetDescendants()) do
        if CONSTRAINT_CLASSES[d.ClassName] then
            if involvesAnyCharacter(d) then continue end  -- [CM] tüm karakterler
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
    if State.vehicle then
        for p, orig in pairs(State.savedCollide) do
            if p and p.Parent then pcall(function() p.CanCollide = orig end) end
        end
        for p, grp in pairs(State.savedCollideGrp) do
            if p and p.Parent and grp then
                pcall(function() p.CollisionGroup = grp end)
            end
        end
        for p, anc in pairs(State.savedAnchored) do
            if p and p.Parent then pcall(function() p.Anchored = anc end) end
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
    State.vFlingBase = nil
    State.vFlingAngle = 0
    -- [AY] feature flag'lerini de sıfırla
    State.fly = false
    State.myLook = false
    State.spin = false
    State.vFling = false
    if State.noclip then
        State.noclip = false
        -- karakter noclip restore
        if State.savedCharCollide then
            for d, orig in pairs(State.savedCharCollide) do
                if d and d.Parent then
                    pcall(function() d.CanCollide = orig end)
                end
            end
            State.savedCharCollide = nil
        end
    end
    -- [A/B/C] toggle'ları da senkronla
    for name, tgl in pairs(State.toggles) do
        if name == "fly" or name == "look" or name == "spin" or name == "vFling" or name == "noclip" then
            tgl.set(false)
        end
    end
    if State.vehicleLabel then
        pcall(function() State.vehicleLabel.Text = "Vehicle: None" end)
    end
    updateStatus()
end

local function capture(seat, preFound)
    if not seat or not seat.Parent then return end
    if State.capturing then return end  -- [CE]
    local veh = preFound or findVehicle(seat)
    if not veh then log("No vehicle found.") return end
    if veh == State.vehicle then return end  -- [3]
    local parts = collectParts(veh)
    if #parts == 0 then log("No parts.") return end
    local primary = pickPrimary(veh, parts)
    if not primary then log("No primary.") return end

    State.capturing = true  -- [CE]
    if State.vehicle then restoreVehicle() end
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
    State.capturing = false  -- [CE]
end

--=============== MOVEMENT ===============
-- [X/Y] offset-based applyDelta - drift fix + batch pcall
local function applyDelta(delta)
    if not State.primary or not State.primary.Parent then return end
    local newPrimary = delta * State.primary.CFrame
    pcall(function()
        State.primary.CFrame = newPrimary
        for p, offset in pairs(State.parts) do
            if p ~= State.primary and p and p.Parent then
                p.CFrame = newPrimary * offset
            end
        end
    end)
    -- karakter takip (sadece otururken değil)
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
local function sourcePosition()
    if State.primary and State.primary.Parent then
        return State.primary.Position
    end
    local char = lp.Character
    local hrp = char and char:FindFirstChild("HumanoidRootPart")
    return hrp and hrp.Position or nil
end

-- [N] deep BV search + [AJ] anchored skip + [CU] dead check
local function flingChar(char, sourcePos, power)
    if not char then return end
    local hrp = char:FindFirstChild("HumanoidRootPart")
    if not hrp then return end
    if hrp.Anchored then return end  -- [AJ]
    if not sourcePos then return end
    local hum = char:FindFirstChildOfClass("Humanoid")
    if hum and hum.Health <= 0 then return end  -- [CU] dead skip

    local diff  = hrp.Position - sourcePos
    local horiz = Vector3.new(diff.X, 0, diff.Z)
    local dir
    if horiz.Magnitude > 0.1 then
        dir = horiz.Unit
    else
        local angle = math.random() * math.pi * 2
        dir = Vector3.new(math.cos(angle), 0, math.sin(angle))
    end

    local lift = diff.Y > 10 and FLING_LIFT_HIGH or FLING_LIFT
    local finalDir = (dir + Vector3.new(0, lift, 0)).Unit
    local spd = power * FLING_MULT

    -- [N] tüm body mover'ları temizle (Torso/UpperTorso dahil)
    for _, c in ipairs(char:GetDescendants()) do
        if c:IsA("BodyVelocity") or c:IsA("BodyAngularVelocity") then
            pcall(function() c:Destroy() end)
        end
    end

    local bv = Instance.new("BodyVelocity")
    bv.MaxForce = Vector3.new(MAX_FORCE, MAX_FORCE, MAX_FORCE)  -- [AI]
    bv.Velocity = finalDir * spd
    bv.Parent = hrp

    -- [AV] pcall log
    local ok1 = pcall(function() hrp.AssemblyLinearVelocity = finalDir * spd end)
    if not ok1 then log("AssemblyVelocity set failed") end
    pcall(function() hrp.Velocity = finalDir * spd end)
    pcall(function() hrp.AssemblyAngularVelocity = Vector3.new(0,0,0) end)
    pcall(function() hrp.RotVelocity = Vector3.new(0,0,0) end)

    task.delay(BV_LIFETIME, function()
        if bv and bv.Parent then pcall(function() bv:Destroy() end) end
    end)
end

--=============== SCANNER ===============
-- [T] pcall + [CM] driver check + [BD] suppress + [CC] streaming detection
task.spawn(function()
    while State.running and task.wait(SCAN_INTERVAL) do
        pcall(function()
            local char = lp.Character
            if not char then return end
            local hum = char:FindFirstChildOfClass("Humanoid")
            if not hum then return end

            if hum.Sit and hum.SeatPart then
                local seat = hum.SeatPart
                if seat:IsA("Seat") and not State.suppressCapture then
                    -- [CM] sadece sürücüyken capture et
                    if isDriverOf(seat) then
                        local veh = findVehicle(seat)
                        if veh and veh ~= State.vehicle then
                            capture(seat, veh)
                        end
                    end
                end
            elseif State.vehicle and not hum.Sit then
                -- araçtan çıktı — restore
                restoreVehicle()
                log("Vehicle exited.")
            end

            -- [CC] streaming detection
            if State.vehicle then
                local alive = 0
                for p in pairs(State.parts) do
                    if p and p.Parent then alive += 1 end
                end
                if alive == 0 then
                    log("Vehicle streamed out.")
                    restoreVehicle()
                end
            end
        end)
    end
end)

--=============== FEATURE LOOPS ===============
State.conns.heartbeat = RunService.Heartbeat:Connect(function(dt)
    if not State.running then return end
    if not State.primary or not State.primary.Parent then
        -- [F] primary öldüyse sessizce ölme
        if State.vehicle and not State.vehicle.Parent then
            restoreVehicle()
            log("Vehicle lost — restored.")
        end
        return
    end

    dt = math.min(dt, MAX_DT)  -- [BG]

    if State.fly then
        local look  = cam.CFrame.LookVector
        local right = cam.CFrame.RightVector
        local up    = Vector3.new(0, 1, 0)
        local i = State.flyInput
        local dir = look * (i.f - i.b) + right * (i.r - i.l) + up * (i.u - i.d)
        if dir.Magnitude > 0.01 then
            local delta = dir.Unit * State.flyPower * FLY_MULT * dt
            movePrimaryBy(delta)
            -- [CB] vfling base'i de kaydır
            if State.vFling and State.vFlingBase then
                State.vFlingBase = State.vFlingBase + delta
            end
        end
    end

    if State.myLook then
        local look = cam.CFrame.LookVector
        if look.Magnitude > 0.01 then  -- [AG]
            local pos = State.primary.Position
            local target = CFrame.lookAt(pos, pos + look)
            local cur = State.primary.CFrame
            local alpha = math.min(1, dt * 7)
            movePrimaryTo(cur:Lerp(target, alpha))
        end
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

    -- [AU] loopFling - tek artırma noktası
    if State.loopFling and #State.loopTargets > 0 then
        local now = os.clock()
        if now - State.loopLast >= LOOP_COOLDOWN then
            local idx = (State.loopCycle % #State.loopTargets) + 1
            local target = State.loopTargets[idx]
            local acted = false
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
                            acted = true
                        end
                    else
                        acted = true  -- airborne skip
                    end
                else
                    acted = true  -- no hrp
                end
            else
                acted = true  -- dead target
            end
            if acted then
                State.loopCycle += 1
                State.loopLast = now
            end
        end
    end
end)

--=============== CLICK FLING ===============
-- [CD] touch fix + [I] nil filter + [AX] hitbox expansion + [Z] NPC allowed
State.conns.inputBegan = UserInputService.InputBegan:Connect(function(input, processed)
    if processed then return end
    if not State.running then return end
    if not State.clickFling then return end
    if input.UserInputType ~= Enum.UserInputType.MouseButton1
       and input.UserInputType ~= Enum.UserInputType.Touch then return end

    local pos = input.Position
    local unitRay = cam:ScreenPointToRay(pos.X, pos.Y)

    local filter = {}  -- [I] nil filter
    if lp.Character then table.insert(filter, lp.Character) end
    if State.vehicle then table.insert(filter, State.vehicle) end

    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = filter

    local result = Workspace:Raycast(unitRay.Origin, unitRay.Direction * 500, params)
    local char
    if result then
        char = result.Instance:FindFirstAncestorOfClass("Model")
    end

    -- [AX] hitbox expansion - raycast ıskalarsa cone search
    if not char then
        local rayDir = unitRay.Direction.Unit
        local best, bestDist
        for _, p in ipairs(Players:GetPlayers()) do
            if p ~= lp and p.Character then
                local hrp = p.Character:FindFirstChild("HumanoidRootPart")
                if hrp then
                    local toHrp = hrp.Position - unitRay.Origin
                    local dist = toHrp.Magnitude
                    if dist < 500 then
                        local dot = toHrp.Unit:Dot(rayDir)
                        if dot > 0.95 then
                            if not best or dist < bestDist then
                                best, bestDist = p.Character, dist
                            end
                        end
                    end
                end
            end
        end
        char = best
    end

    if not char or char == lp.Character then return end
    if not char:FindFirstChildOfClass("Humanoid") then return end
    -- [Z] NPC filter kaldırıldı - tüm karakterler fling'lenir

    local src = sourcePosition()
    if not src then return end
    flingChar(char, src, State.clickFlingPower)
end)

--=============== WALK FLING ===============
task.spawn(function()
    while State.running and task.wait(0.05) do
        if not State.walkFling then continue end
        pcall(function()  -- [T]
            local char = lp.Character
            if not char then return end
            local hrp = char:FindFirstChild("HumanoidRootPart")
            if not hrp then return end
            local myPos = hrp.Position
            for _, p in ipairs(Players:GetPlayers()) do
                if p ~= lp and p.Character then
                    local theirHRP = p.Character:FindFirstChild("HumanoidRootPart")
                    if theirHRP then
                        if (theirHRP.Position - myPos).Magnitude < WALK_RADIUS then
                            flingChar(p.Character, myPos, State.walkFlingPower)
                        end
                    end
                end
            end
        end)
    end
end)

--=============== NOCLIP (CA/CQ) ===============
local function setNoclip(enabled)
    -- vehicle parts
    if State.parts then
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
    -- [CA] karakter parts
    local char = lp.Character
    if char then
        if enabled then
            if not State.savedCharCollide then
                State.savedCharCollide = {}
                for _, d in ipairs(char:GetDescendants()) do
                    if d:IsA("BasePart") then
                        State.savedCharCollide[d] = d.CanCollide
                        d.CanCollide = false
                    end
                end
            end
        elseif State.savedCharCollide then
            for d, orig in pairs(State.savedCharCollide) do
                if d and d.Parent then
                    pcall(function() d.CanCollide = orig end)
                end
            end
            State.savedCharCollide = nil
        end
    end
end

-- [CQ] character respawn - noclip'i yeniden uygula
State.conns.charAdded = lp.CharacterAdded:Connect(function(newChar)
    if State.noclip then
        task.wait(0.1)
        if newChar and newChar.Parent and State.noclip then
            State.savedCharCollide = {}
            for _, d in ipairs(newChar:GetDescendants()) do
                if d:IsA("BasePart") then
                    State.savedCharCollide[d] = d.CanCollide
                    d.CanCollide = false
                end
            end
        end
    end
end)

--=============== ESP ===============
local function clearESP()
    for _, hl in pairs(State.espHLs) do
        if hl and hl.Parent then hl:Destroy() end
    end
    State.espHLs = {}
end

-- [AM] per-player rebuild + [CT] pcall
local function rebuildHighlight(player)
    if State.espHLs[player] then
        pcall(function() State.espHLs[player]:Destroy() end)
        State.espHLs[player] = nil
    end
    if not State.esp then return end
    if not table.find(State.espTargets, player) then return end
    if not player or not player.Character or not player.Character.Parent then return end
    pcall(function()
        local hl = Instance.new("Highlight")
        hl.Adornee          = player.Character
        hl.FillColor        = Color3.fromRGB(255, 60, 80)
        hl.OutlineColor     = Color3.fromRGB(255, 200, 80)
        hl.FillTransparency = 0.35
        hl.OutlineTransparency = 0
        hl.DepthMode        = Enum.HighlightDepthMode.AlwaysOnTop
        hl.Parent           = player.Character
        State.espHLs[player] = hl
    end)
end

local function refreshESP()
    clearESP()
    if not State.esp then return end
    for _, player in ipairs(State.espTargets) do
        rebuildHighlight(player)
    end
end

local function ensureESPConn(player)
    if State.espConns[player] then return end
    State.espConns[player] = player.CharacterAdded:Connect(function()
        if State.esp and table.find(State.espTargets, player) then
            task.wait(0.1)
            -- [AN] recheck
            if State.esp and table.find(State.espTargets, player) then
                rebuildHighlight(player)
            end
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
        Text = "Car Menu v8",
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
        Size = UDim2.new(1, -16, 0, 44),
        Position = UDim2.new(0, 8, 0, 46),
        BackgroundColor3 = Color3.fromRGB(20, 24, 34),
        BorderSizePixel = 0,
    }, main)
    make("UICorner", {CornerRadius = UDim.new(0, 8)}, infoBar)
    State.vehicleLabel = make("TextLabel", {
        Text = "Vehicle: None - sit in a car",
        Size = UDim2.new(1, -12, 0, 18),
        Position = UDim2.new(0, 6, 0, 3),
        BackgroundTransparency = 1,
        TextColor3 = Color3.fromRGB(150, 220, 180),
        Font = Enum.Font.GothamBold, TextSize = 11,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
    }, infoBar)
    State.statusLabel = make("TextLabel", {
        Text = "Ready",
        Size = UDim2.new(1, -12, 0, 18),
        Position = UDim2.new(0, 6, 0, 22),
        BackgroundTransparency = 1,
        TextColor3 = Color3.fromRGB(140, 150, 170),
        Font = Enum.Font.Gotham, TextSize = 10,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
    }, infoBar)

    local tabBar = make("Frame", {
        Size = UDim2.new(1, 0, 0, 38),
        Position = UDim2.new(0, 0, 0, 94),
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
        Size = UDim2.new(1, -16, 1, -140),
        Position = UDim2.new(0, 8, 0, 134),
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

    for i, name in ipairs(State.tabOrder) do
        local btn = make("TextButton", {
            Text = name, Size = UDim2.new(0, 68, 0, 28),
            BackgroundColor3 = Color3.fromRGB(40, 46, 64),
            TextColor3 = Color3.fromRGB(220, 220, 230),
            Font = Enum.Font.GothamMedium, TextSize = 12,
            BorderSizePixel = 0, AutoButtonColor = true,
            LayoutOrder = i,  -- [D] explicit order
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
    makeDraggable(tb, tb)  -- [CM drag fix] handle = tb
    State.toggleBtn = tb
    return gui, main
end

--=============== TAB BUILDERS ===============
-- [D] layout order helper
local function makeOrdered()
    local n = 0
    return function() n += 1; return n end
end

local function buildFlyTab(parent)
    local ord = makeOrdered()
    local row = makeToggle(parent, "Enable Vehicle Fly", false, function(on)
        State.fly = on
        if on then
            if not State.miniPanel and State.buildMiniPanel then
                State.miniPanel = State.buildMiniPanel()
            end
            if State.miniPanel then State.miniPanel.Visible = true end
        else
            if State.miniPanel then State.miniPanel.Visible = false end
            -- [U] flyInput reset
            for k in pairs(State.flyInput) do State.flyInput[k] = 0 end
        end
    end, "fly")
    row.LayoutOrder = ord()
    makePowerInput(parent, "Fly Power", 100, function(v) State.flyPower = v end, PRESETS_SMALL).LayoutOrder = ord()
    make("TextLabel", {
        Text = "Sit in vehicle once. Use mini panel to fly.",
        Size = UDim2.new(1, 0, 0, 34),
        BackgroundColor3 = Color3.fromRGB(38, 44, 60),
        TextColor3 = Color3.fromRGB(150, 160, 180),
        Font = Enum.Font.Gotham, TextSize = 11, TextWrapped = true,
        LayoutOrder = ord(),
    }, parent)
end

local function buildLookTab(parent)
    makeToggle(parent, "Enable MyLook", false, function(on) State.myLook = on end, "look")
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
    end, "noclip")
    make("TextLabel", {
        Text = "Vehicle and character pass through walls.",
        Size = UDim2.new(1, 0, 0, 40),
        BackgroundColor3 = Color3.fromRGB(38, 44, 60),
        TextColor3 = Color3.fromRGB(150, 160, 180),
        Font = Enum.Font.Gotham, TextSize = 11, TextWrapped = true,
    }, parent)
end

local function buildSpinTab(parent)
    makeToggle(parent, "Enable Vehicle Spin", false, function(on) State.spin = on end, "spin")
    makePowerInput(parent, "Spin Power", 100, function(v) State.spinPower = v end, PRESETS_SMALL)
end

local function buildFlingTab(parent)
    local ord = makeOrdered()
    local function sectionHeader(text)
        make("TextLabel", {
            Text = text, Size = UDim2.new(1, 0, 0, 22),
            BackgroundTransparency = 1,
            TextColor3 = Color3.fromRGB(120, 200, 170),
            Font = Enum.Font.GothamBold, TextSize = 13,
            TextXAlignment = Enum.TextXAlignment.Left,
            LayoutOrder = ord(),
        }, parent)
    end
    local function divider()
        make("Frame", {
            Size = UDim2.new(1, 0, 0, 1),
            BackgroundColor3 = Color3.fromRGB(60, 70, 90), BorderSizePixel = 0,
            LayoutOrder = ord(),
        }, parent)
    end

    sectionHeader("Vehicle Fling")
    local vft = makeToggle(parent, "Enable Vehicle Fling", false, function(on)
        State.vFling = on
        if not on then
            State.vFlingBase = nil  -- [CK]
            State.vFlingAngle = 0
        end
    end, "vFling")
    vft.LayoutOrder = ord()
    makePowerInput(parent, "Fling Spin Power", 100, function(v) State.vFlingPower = v end, PRESETS_SMALL).LayoutOrder = ord()
    divider()

    sectionHeader("Click Fling (works out of car too)")
    makeToggle(parent, "Enable Click Fling", false, function(on) State.clickFling = on end).LayoutOrder = ord()
    makePowerInput(parent, "Click Fling Power", 50000, function(v) State.clickFlingPower = v end, PRESETS_BIG).LayoutOrder = ord()
    divider()

    sectionHeader("Walk Fling")
    makeToggle(parent, "Enable Walk Fling", false, function(on) State.walkFling = on end).LayoutOrder = ord()
    makePowerInput(parent, "Walk Fling Power", 50000, function(v) State.walkFlingPower = v end, PRESETS_BIG).LayoutOrder = ord()
    divider()

    sectionHeader("Loop Fling")
    makeToggle(parent, "Enable Loop Fling", false, function(on)
        State.loopFling = on
        State.loopCycle = 0
        State.loopLast = 0
    end).LayoutOrder = ord()
    makePowerInput(parent, "Loop Fling Power", 50000, function(v) State.loopPower = v end, PRESETS_BIG).LayoutOrder = ord()

    local lf = make("Frame", {
        Size = UDim2.new(1, 0, 0, 140),
        BackgroundColor3 = Color3.fromRGB(32, 38, 52),
        BorderSizePixel = 0, LayoutOrder = ord(),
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
        pcall(function()  -- [V]
            for _, c in ipairs(scroll:GetChildren()) do
                if c:IsA("TextButton") then c:Destroy() end
            end
            for i, p in ipairs(Players:GetPlayers()) do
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
                        LayoutOrder = i,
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
        end)
    end
    refresh()
    State.conns.loopPlayerAdded = Players.PlayerAdded:Connect(refresh)
    State.conns.loopPlayerRemoving = Players.PlayerRemoving:Connect(function(p)
        local idx = table.find(State.loopTargets, p)
        if idx then table.remove(State.loopTargets, idx) end
        refresh()
    end)
end

local function buildESPTab(parent)
    local ord = makeOrdered()
    makeToggle(parent, "Enable ESP", false, function(on)
        State.esp = on
        refreshESP()
    end).LayoutOrder = ord()
    local lf = make("Frame", {
        Size = UDim2.new(1, 0, 0, 200),
        BackgroundColor3 = Color3.fromRGB(32, 38, 52),
        BorderSizePixel = 0, LayoutOrder = ord(),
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
        pcall(function()  -- [V]
            for _, c in ipairs(scroll:GetChildren()) do
                if c:IsA("TextButton") then c:Destroy() end
            end
            for i, p in ipairs(Players:GetPlayers()) do
                if p ~= lp then
                    ensureESPConn(p)
                    local isSel = table.find(State.espTargets, p) ~= nil
                    local btn = make("TextButton", {
                        Text = p.DisplayName .. (isSel and "  [ON]" or ""),
                        Size = UDim2.new(1, 0, 0, 26),
                        BackgroundColor3 = isSel and Color3.fromRGB(70, 190, 140)
                            or Color3.fromRGB(48, 54, 74),
                        TextColor3 = Color3.fromRGB(230, 230, 240),
                        Font = Enum.Font.GothamMedium, TextSize = 12,
                        BorderSizePixel = 0, AutoButtonColor = true,
                        LayoutOrder = i,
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
        end)
    end
    refresh()
    State.conns.espPlayerAdded = Players.PlayerAdded:Connect(refresh)
    State.conns.espPlayerRemoving = Players.PlayerRemoving:Connect(function(p)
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
    local ord = makeOrdered()
    make("TextLabel", {
        Text = "Vehicle Detection", Size = UDim2.new(1, 0, 0, 22),
        BackgroundTransparency = 1,
        TextColor3 = Color3.fromRGB(120, 200, 170),
        Font = Enum.Font.GothamBold, TextSize = 13,
        TextXAlignment = Enum.TextXAlignment.Left,
        LayoutOrder = ord(),
    }, parent)
    local fdb = makeButton(parent, "Force Detect Vehicle", UDim2.new(1, 0, 0, 42), function()
        local char = lp.Character
        if not char then log("No character") return end
        local hum = char:FindFirstChildOfClass("Humanoid")
        if not hum then log("No humanoid") return end
        if not hum.SeatPart then log("Not seated") return end
        if not hum.SeatPart:IsA("Seat") then log("Not a seat class") return end
        if not isDriverOf(hum.SeatPart) then log("Not the driver") return end
        local veh = findVehicle(hum.SeatPart)
        if veh then
            State.vehicle = nil  -- [3] force re-capture
            capture(hum.SeatPart, veh)
        else
            log("No vehicle ancestor found")
        end
    end)
    fdb.LayoutOrder = ord()

    make("TextLabel", {
        Text = "Menu Controls", Size = UDim2.new(1, 0, 0, 22),
        BackgroundTransparency = 1,
        TextColor3 = Color3.fromRGB(120, 200, 170),
        Font = Enum.Font.GothamBold, TextSize = 13,
        TextXAlignment = Enum.TextXAlignment.Left,
        LayoutOrder = ord(),
    }, parent)

    -- [A/B/C] shutdown - toggle'ları senkronla
    local sd = makeButton(parent, "Shutdown (disable all)", UDim2.new(1, 0, 0, 42), function()
        for name, tgl in pairs(State.toggles) do
            tgl.set(false)
        end
        if State.noclip then setNoclip(false) end
        State.noclip = false
        State.esp = false
        clearESP()
        State.espTargets = {}
        if State.miniPanel then State.miniPanel.Visible = false end
        if State.gui then State.gui.Enabled = false end
        updateStatus()
        if not State.reopenBtn or not State.reopenBtn.Parent then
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
    sd.LayoutOrder = ord()

    -- [2] Hide Menu artık sadece mainFrame gizler, CM butonu görünür
    local hm = makeButton(parent, "Hide Menu", UDim2.new(1, 0, 0, 42), function()
        if State.mainFrame then State.mainFrame.Visible = false end
    end)
    hm.LayoutOrder = ord()

    -- [BD] restore with suppressCapture
    local rv = makeButton(parent, "Restore Vehicle", UDim2.new(1, 0, 0, 42), function()
        restoreVehicle()
        State.suppressCapture = true
        task.delay(1, function() State.suppressCapture = false end)
        log("Vehicle restored. Exit and re-sit to re-capture.")
    end)
    rv.LayoutOrder = ord()
end

--=============== MINI PANEL ===============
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
    -- [B] toggle sync + [U] flyInput reset
    closeX.MouseButton1Click:Connect(function()
        panel.Visible = false
        if State.toggles.fly then State.toggles.fly.set(false) end
        State.fly = false
        for k in pairs(State.flyInput) do State.flyInput[k] = 0 end
        updateStatus()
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
State.buildMiniPanel = buildMiniPanel

--=============== BUILD ===============
local gui, main = buildUI()
buildFlyTab(State.content["Fly"])
buildLookTab(State.content["Look"])
buildNoclipTab(State.content["Noclip"])
buildSpinTab(State.content["Spin"])
buildFlingTab(State.content["Fling"])
buildESPTab(State.content["ESP"])
buildSetTab(State.content["Set"])

log("v8 ready")

-- [AF] cleanup registration for re-execution
_G.CarMenuCleanup = function()
    State.running = false
    for _, c in pairs(State.conns) do
        pcall(function() c:Disconnect() end)
    end
    State.conns = {}
    for _, hl in pairs(State.espHLs) do
        if hl and hl.Parent then pcall(function() hl:Destroy() end) end
    end
    for _, conn in pairs(State.espConns) do
        pcall(function() conn:Disconnect() end)
    end
    State.espConns = {}
    if State.gui then pcall(function() State.gui:Destroy() end) end
    if State.reopenBtn then pcall(function() State.reopenBtn:Destroy() end) end
    if State.miniPanel then pcall(function() State.miniPanel:Destroy() end) end
    State.parts = {}
    State.savedConstraints = {}
end
