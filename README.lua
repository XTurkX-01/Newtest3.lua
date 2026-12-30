-- VehicleMenu.lua | Executor script (Arceus X uyumlu)
-- PlayerGui kullanilir | Menu Toggle: K
-- Sürüm: 3.1

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Stats = game:GetService("Stats")
local HttpService = game:GetService("HttpService")

local player = Players.LocalPlayer

--================= CORE =================
local Core = { connections = {}, instances = {}, errors = {}, running = true, onError = nil }

function Core:track(conn) table.insert(self.connections, conn) return conn end
function Core:trackInstance(inst) table.insert(self.instances, inst) return inst end

function Core:logError(source, message)
	local entry = { source = tostring(source), message = tostring(message), time = os.date("%H:%M:%S") }
	table.insert(self.errors, entry)
	if Core.onError then pcall(Core.onError, entry) end
end

function Core:safeCall(fnName, fn, ...)
	local args = {...}
	local ok, err = pcall(function() fn(table.unpack(args)) end)
	if not ok then Core:logError(fnName, err) end
	return ok
end

function Core:cleanupAll()
	for _, conn in ipairs(self.connections) do pcall(function() conn:Disconnect() end) end
	self.connections = {}
	for _, inst in ipairs(self.instances) do
		pcall(function() if inst and inst.Parent then inst:Destroy() end end)
	end
	self.instances = {}
end

--================= CHARACTER =================
local character = player.Character or player.CharacterAdded:Wait()
local humanoid = character:WaitForChild("Humanoid")
local hrp = character:WaitForChild("HumanoidRootPart")

--================= FORWARD DECLARATIONS =================
local VehicleModule
local VehicleFly
local VehicleFling
local ClickVehicleFling
local isVehicleSeat

--================= WALKFLING =================
local Walkfling = { active = false, power = 25000, spinPower = 50, proximityRange = 6 }
local wfOriginalCanCollide = {}
local wfTouchConns = {}
local wfFlungRecently = {}

local function wfRandomVelocity(power)
	local dir = Vector3.new(math.random(-100, 100), math.random(40, 100), math.random(-100, 100))
	if dir.Magnitude == 0 then dir = Vector3.yAxis end
	return dir.Unit * power
end

local function wfFlingPlayer(targetChar)
	if not targetChar then return end
	local targetHrp = targetChar:FindFirstChild("HumanoidRootPart")
	local targetHumanoid = targetChar:FindFirstChildOfClass("Humanoid")
	if not targetHrp or not targetHumanoid or targetHumanoid.Health <= 0 then return end
	if wfFlungRecently[targetChar] then return end
	wfFlungRecently[targetChar] = true
	task.delay(0.4, function() wfFlungRecently[targetChar] = nil end)

	local attach = Instance.new("Attachment")
	attach.Parent = targetHrp
	local lv = Instance.new("LinearVelocity")
	lv.Attachment0 = attach
	lv.VelocityConstraintMode = Enum.VelocityConstraintMode.Vector
	lv.MaxForce = math.huge
	lv.VectorVelocity = wfRandomVelocity(Walkfling.power)
	lv.Parent = targetHrp
	if Walkfling.spinPower > 0 then
		targetHrp.AssemblyAngularVelocity = Vector3.new(
			math.random(-Walkfling.spinPower, Walkfling.spinPower),
			math.random(-Walkfling.spinPower, Walkfling.spinPower),
			math.random(-Walkfling.spinPower, Walkfling.spinPower)
		)
	end
	task.delay(0.15, function()
		if lv then lv:Destroy() end
		if attach then attach:Destroy() end
	end)
end

local function wfApplyNoclip(state)
	for _, part in ipairs(character:GetDescendants()) do
		if part:IsA("BasePart") then
			if state then
				if wfOriginalCanCollide[part] == nil then wfOriginalCanCollide[part] = part.CanCollide end
				part.CanCollide = false
			elseif wfOriginalCanCollide[part] ~= nil then
				part.CanCollide = wfOriginalCanCollide[part]
			end
		end
	end
	if not state then wfOriginalCanCollide = {} end
end

local function wfHookPlayer(otherPlayer)
	if otherPlayer == player then return end
	local function onChar(otherChar)
		local otherHrp = otherChar:WaitForChild("HumanoidRootPart", 5)
		if not otherHrp then return end
		local conn = Core:track(otherHrp.Touched:Connect(function(hit)
			if not Walkfling.active or not hrp then return end
			if hit and hit:IsDescendantOf(character) then
				wfFlingPlayer(otherChar)
			end
		end))
		table.insert(wfTouchConns, conn)
	end
	if otherPlayer.Character then onChar(otherPlayer.Character) end
	local addedConn = Core:track(otherPlayer.CharacterAdded:Connect(onChar))
	table.insert(wfTouchConns, addedConn)
end

local function wfStart()
	Walkfling.active = true
	wfApplyNoclip(true)
end

local function wfStop()
	Walkfling.active = false
	wfApplyNoclip(false)
end

for _, p in ipairs(Players:GetPlayers()) do wfHookPlayer(p) end
Core:track(Players.PlayerAdded:Connect(wfHookPlayer))

Core:track(Players.PlayerRemoving:Connect(function(p)
	if p.Character then wfFlungRecently[p.Character] = nil end
end))

Core:track(RunService.Heartbeat:Connect(function()
	if not Walkfling.active or not hrp then return end
	local myPos = hrp.Position
	local range = Walkfling.proximityRange
	for _, otherPlayer in ipairs(Players:GetPlayers()) do
		if otherPlayer ~= player and otherPlayer.Character then
			local oHrp = otherPlayer.Character:FindFirstChild("HumanoidRootPart")
			if oHrp and not wfFlungRecently[otherPlayer.Character] then
				local d = (oHrp.Position - myPos).Magnitude
				if d <= range then
					Core:safeCall("WalkflingProximity", function()
						wfFlingPlayer(otherPlayer.Character)
					end)
				end
			end
		end
	end
end))

--================= VEHICLE DETECTION =================
VehicleModule = { selected = nil, selectedPrimary = nil, lastSafeCFrame = nil }

isVehicleSeat = function(inst)
	if not inst or not inst:IsA("BasePart") then return false end
	if inst:IsA("VehicleSeat") then return true end
	if inst:IsA("Seat") then return true end
	return false
end

local function findVehiclePrimary(seat)
	if not seat or not seat.Parent then return nil end
	local model = seat:FindFirstAncestorOfClass("Model")
	if model then
		if model.PrimaryPart and model.PrimaryPart.Parent then
			return model.PrimaryPart
		end
		local biggest, biggestVol = nil, 0
		for _, d in ipairs(model:GetDescendants()) do
			if d:IsA("BasePart") then
				local vol = d.Size.X * d.Size.Y * d.Size.Z
				if vol > biggestVol then biggest, biggestVol = d, vol end
			end
		end
		if biggest then return biggest end
	end
	return seat
end

function VehicleModule.scanNearby(radius)
	local results, seen = {}, {}
	if not hrp then return results end
	for _, inst in ipairs(workspace:GetDescendants()) do
		if isVehicleSeat(inst) then
			local model = inst:FindFirstAncestorOfClass("Model")
			local key = model or inst
			if not seen[key] then
				seen[key] = true
				local primary = findVehiclePrimary(inst)
				if primary and primary:IsA("BasePart") then
					local dist = (primary.Position - hrp.Position).Magnitude
					if not radius or dist <= radius then
						table.insert(results, { seat = inst, primary = primary, distance = dist, model = model })
					end
				end
			end
		end
	end
	table.sort(results, function(a, b) return a.distance < b.distance end)
	return results
end

function VehicleModule.select(seat)
	if not isVehicleSeat(seat) then
		Core:logError("VehicleDetect", "Gecersiz arac koltugu")
		return false
	end
	local primary = findVehiclePrimary(seat)
	if not primary or not primary.Parent then
		Core:logError("VehicleDetect", "Arac govdesi bulunamadi")
		return false
	end
	VehicleModule.selected = seat
	VehicleModule.selectedPrimary = primary
	VehicleModule.lastSafeCFrame = primary.CFrame
	if VehicleFly and VehicleFly.active and VehicleFly.onPrimaryChanged then
		Core:safeCall("VehicleFlyReattach", VehicleFly.onPrimaryChanged)
	end
	if VehicleFling and VehicleFling.active and VehicleFling.rehook then
		Core:safeCall("VehicleFlingRehook", VehicleFling.rehook)
	end
	return true
end

local function attachAutoDetectMount()
	if not humanoid then return end
	Core:track(humanoid:GetPropertyChangedSignal("SeatPart"):Connect(function()
		local seat = humanoid.SeatPart
		if seat and isVehicleSeat(seat) then
			Core:safeCall("AutoDetect", function()
				if VehicleModule and VehicleModule.select then VehicleModule.select(seat) end
			end)
		end
	end))
end

attachAutoDetectMount()

Core:track(player.CharacterAdded:Connect(function(c)
	local wasActive = Walkfling.active
	wfOriginalCanCollide = {}
	character = c
	humanoid = c:WaitForChild("Humanoid")
	hrp = c:WaitForChild("HumanoidRootPart")
	if wasActive then wfStart() end
	task.defer(attachAutoDetectMount)
end))

--================= VOID PROTECTION =================
local VoidProtection = { active = true, threshold = -250 }
Core:track(RunService.Heartbeat:Connect(function()
	if not VoidProtection.active then return end
	local primary = VehicleModule.selectedPrimary
	if not primary or not primary.Parent then return end
	if primary.Position.Y > VoidProtection.threshold then
		VehicleModule.lastSafeCFrame = primary.CFrame
	else
		Core:safeCall("VoidProtection", function()
			local safe = VehicleModule.lastSafeCFrame or (primary.CFrame + Vector3.new(0, 50, 0))
			primary.CFrame = safe + Vector3.new(0, 10, 0)
			primary.AssemblyLinearVelocity = Vector3.zero
			primary.AssemblyAngularVelocity = Vector3.zero
			Core:logError("VoidProtection", "Arac void'den kurtarildi")
		end)
	end
end))

--================= VEHICLE CONTROL =================
local VehicleControl = { active = false, speed = 50, spin = false, spinPower = 3, hover = false, hoverY = 0 }
local vcHeartbeat

local function vcStop()
	VehicleControl.active = false
	if vcHeartbeat then vcHeartbeat:Disconnect() vcHeartbeat = nil end
	local primary = VehicleModule.selectedPrimary
	if primary and primary.Parent then primary.AssemblyAngularVelocity = Vector3.zero end
end

local function vcStart()
	local primary = VehicleModule.selectedPrimary
	if not primary then Core:logError("VehicleControl", "Once bir arac secmelisin") return end
	VehicleControl.active = true
	VehicleControl.hoverY = primary.Position.Y
	vcHeartbeat = Core:track(RunService.Heartbeat:Connect(function()
		local p = VehicleModule.selectedPrimary
		if not p or not p.Parent then
			Core:logError("VehicleControl", "Vehicle Lost")
			vcStop()
			return
		end
		if VehicleControl.spin then
			p.AssemblyAngularVelocity = Vector3.new(0, VehicleControl.spinPower, 0)
		end
		if VehicleModule.selected and VehicleModule.selected:IsA("VehicleSeat") then
			VehicleModule.selected.MaxSpeed = VehicleControl.speed
		elseif VehicleControl.active then
			local forward = p.CFrame.LookVector
			local vel = p.AssemblyLinearVelocity
			local fwdVel = vel:Dot(forward)
			if fwdVel < VehicleControl.speed then
				p.AssemblyLinearVelocity = vel + forward * (VehicleControl.speed - fwdVel)
			end
		end
		if VehicleControl.hover then
			local targetY = VehicleControl.hoverY or p.Position.Y
			local diff = targetY - p.Position.Y
			local vel = p.AssemblyLinearVelocity
			p.AssemblyLinearVelocity = Vector3.new(vel.X, diff * 4, vel.Z)
		end
	end))
end

local function vcBrake()
	local p = VehicleModule.selectedPrimary
	if p and p.Parent then
		p.AssemblyLinearVelocity = Vector3.zero
		p.AssemblyAngularVelocity = Vector3.zero
	end
end

--================= VEHICLE FLY =================
VehicleFly = { active = false, speed = 2000, sensitivity = 1, verticalBias = 0, MAX_SPEED = 10000 }
local vfInput = { forward = false, backward = false, left = false, right = false, up = false, down = false }
local vfAttach, vfLV, vfAO, vfConn
local vfCurrentPrimary = nil

local function vfDestroyConstraints()
	if vfLV then vfLV:Destroy() vfLV = nil end
	if vfAO then vfAO:Destroy() vfAO = nil end
	if vfAttach then vfAttach:Destroy() vfAttach = nil end
end

local function vfCreateConstraints(primary)
	vfDestroyConstraints()
	vfAttach = Instance.new("Attachment")
	vfAttach.Parent = primary

	vfLV = Instance.new("LinearVelocity")
	vfLV.Attachment0 = vfAttach
	vfLV.VelocityConstraintMode = Enum.VelocityConstraintMode.Vector
	vfLV.MaxForce = math.huge
	vfLV.VectorVelocity = Vector3.zero
	vfLV.Parent = primary

	vfAO = Instance.new("AlignOrientation")
	vfAO.Attachment0 = vfAttach
	vfAO.Mode = Enum.OrientationAlignmentMode.OneAttachment
	vfAO.MaxTorque = math.huge
	vfAO.Responsiveness = 15
	vfAO.Parent = primary
	vfCurrentPrimary = primary
end

local function vfStop()
	VehicleFly.active = false
	for k in pairs(vfInput) do vfInput[k] = false end
	if vfConn then vfConn:Disconnect() vfConn = nil end
	local p = vfCurrentPrimary
	if p and p.Parent then
		p.AssemblyLinearVelocity = Vector3.zero
		p.AssemblyAngularVelocity = Vector3.zero
	end
	vfDestroyConstraints()
	vfCurrentPrimary = nil
end

local function vfStart()
	local primary = VehicleModule.selectedPrimary
	if not primary or not primary.Parent then
		Core:logError("VehicleFly", "Once gecerli bir arac secmelisin")
		return false
	end
	vfStop()
	VehicleFly.active = true
	vfCreateConstraints(primary)

	vfConn = Core:track(RunService.RenderStepped:Connect(function()
		local p = VehicleModule.selectedPrimary
		if not p or not p.Parent then
			Core:logError("VehicleFly", "Vehicle Lost")
			vfStop()
			return
		end
		if p ~= vfCurrentPrimary then
			Core:safeCall("VehicleFlyReattach", function()
				vfCreateConstraints(p)
			end)
		end
		if not vfLV or not vfLV.Parent then
			Core:logError("VehicleFly", "Constraint Lost")
			vfStop()
			return
		end
		local cam = workspace.CurrentCamera
		if not cam then return end
		local look = cam.CFrame.LookVector
		local right = cam.CFrame.RightVector
		local move = Vector3.zero
		if vfInput.forward then move += look end
		if vfInput.backward then move -= look end
		if vfInput.right then move += right end
		if vfInput.left then move -= right end
		if vfInput.up then move += Vector3.yAxis end
		if vfInput.down then move -= Vector3.yAxis end

		local speed = math.clamp(VehicleFly.speed, 10, VehicleFly.MAX_SPEED)
		if move.Magnitude > 0 then
			vfLV.VectorVelocity = move.Unit * speed * VehicleFly.sensitivity + Vector3.new(0, VehicleFly.verticalBias, 0)
		else
			vfLV.VectorVelocity = Vector3.new(0, VehicleFly.verticalBias, 0)
		end
	end))
	return true
end

VehicleFly.onPrimaryChanged = function()
	if not VehicleFly.active then return end
	local p = VehicleModule.selectedPrimary
	if not p or not p.Parent then vfStop() return end
	vfCreateConstraints(p)
end

--================= VEHICLE FLING =================
VehicleFling = { active = false, power = 25000, refreshInterval = 2 }
local vehFlingConns = {}
local vehFlungRecently = {}

local function vehFlingPlayerChar(targetChar, awayFromPos)
	if not targetChar then return end
	local targetHrp = targetChar:FindFirstChild("HumanoidRootPart")
	local targetHumanoid = targetChar:FindFirstChildOfClass("Humanoid")
	if not targetHrp or not targetHumanoid or targetHumanoid.Health <= 0 then return end
	if vehFlungRecently[targetChar] then return end
	vehFlungRecently[targetChar] = true
	task.delay(0.4, function() vehFlungRecently[targetChar] = nil end)

	local dir = (targetHrp.Position - awayFromPos)
	if dir.Magnitude < 0.1 then dir = Vector3.new(math.random(-10,10), 10, math.random(-10,10)) end
	dir = (dir.Unit + Vector3.new(0, 0.6, 0)).Unit

	local attach = Instance.new("Attachment")
	attach.Parent = targetHrp
	local lv = Instance.new("LinearVelocity")
	lv.Attachment0 = attach
	lv.VelocityConstraintMode = Enum.VelocityConstraintMode.Vector
	lv.MaxForce = math.huge
	lv.VectorVelocity = dir * VehicleFling.power
	lv.Parent = targetHrp
	task.delay(0.15, function()
		if lv then lv:Destroy() end
		if attach then attach:Destroy() end
	end)
end

local function vehFlingRehook()
	for _, c in ipairs(vehFlingConns) do pcall(function() c:Disconnect() end) end
	vehFlingConns = {}
	if not VehicleFling.active then return end
	local primary = VehicleModule.selectedPrimary
	if not primary then return end
	local model = primary:FindFirstAncestorOfClass("Model")
	local parts = {}
	if model then
		for _, d in ipairs(model:GetDescendants()) do
			if d:IsA("BasePart") then table.insert(parts, d) end
		end
	else
		table.insert(parts, primary)
	end
	for _, part in ipairs(parts) do
		local conn = Core:track(part.Touched:Connect(function(hit)
			if not VehicleFling.active then return end
			local hitChar = hit:FindFirstAncestorOfClass("Model")
			local hitPlayer = hitChar and Players:GetPlayerFromCharacter(hitChar)
			if hitPlayer and hitPlayer ~= player then
				local seat = VehicleModule.selected
				if seat and seat.Occupant and seat.Occupant.Parent == hitChar then return end
				Core:safeCall("VehicleFling", function()
					vehFlingPlayerChar(hitChar, primary.Position)
				end)
			end
		end))
		table.insert(vehFlingConns, conn)
	end
end

VehicleFling.rehook = vehFlingRehook

Core:track(Players.PlayerAdded:Connect(function()
	if VehicleFling.active then
		task.delay(0.5, function() Core:safeCall("VehicleFlingRehook", vehFlingRehook) end)
	end
end))

Core:track(Players.PlayerRemoving:Connect(function(p)
	if p.Character then vehFlungRecently[p.Character] = nil end
end))

task.spawn(function()
	while Core.running do
		task.wait(VehicleFling.refreshInterval)
		if VehicleFling.active then
			Core:safeCall("VehicleFlingRehook", vehFlingRehook)
		end
	end
end)

local function vfl_Start()
	if not VehicleModule.selectedPrimary then
		Core:logError("VehicleFling", "Once arac secmelisin")
		return false
	end
	VehicleFling.active = true
	vehFlingRehook()
	return true
end

local function vfl_Stop()
	VehicleFling.active = false
	for _, c in ipairs(vehFlingConns) do pcall(function() c:Disconnect() end) end
	vehFlingConns = {}
end

--================= CLICK VEHICLE FLING =================
ClickVehicleFling = { active = false, power = 25000, spinPower = 20, range = 1000 }

local function cvfLaunchVehicle(primary, awayFrom)
	if not primary or not primary.Parent then return end
	local dir = (primary.Position - awayFrom)
	if dir.Magnitude < 0.1 then dir = Vector3.new(math.random(-10,10), 10, math.random(-10,10)) end
	dir = (dir.Unit + Vector3.new(0, 0.8, 0)).Unit

	local attach = Instance.new("Attachment")
	attach.Parent = primary
	local lv = Instance.new("LinearVelocity")
	lv.Attachment0 = attach
	lv.VelocityConstraintMode = Enum.VelocityConstraintMode.Vector
	lv.MaxForce = math.huge
	lv.VectorVelocity = dir * ClickVehicleFling.power
	lv.Parent = primary

	if ClickVehicleFling.spinPower > 0 then
		primary.AssemblyAngularVelocity = Vector3.new(
			math.random(-ClickVehicleFling.spinPower, ClickVehicleFling.spinPower),
			math.random(-ClickVehicleFling.spinPower, ClickVehicleFling.spinPower),
			math.random(-ClickVehicleFling.spinPower, ClickVehicleFling.spinPower)
		)
	end

	task.delay(0.2, function()
		if lv then lv:Destroy() end
		if attach then attach:Destroy() end
	end)
end

Core:track(UserInputService.InputBegan:Connect(function(input, processed)
	if processed or not ClickVehicleFling.active then return end
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		Core:safeCall("ClickVehicleFling", function()
			local cam = workspace.CurrentCamera
			if not cam then return end
			local ray = cam:ViewportPointToRay(input.Position.X, input.Position.Y)
			local params = RaycastParams.new()
			params.FilterType = Enum.RaycastFilterType.Exclude
			params.FilterDescendantsInstances = {character}
			local result = workspace:Raycast(ray.Origin, ray.Direction * ClickVehicleFling.range, params)
			if result and result.Instance then
				local hitModel = result.Instance:FindFirstAncestorOfClass("Model")
				if hitModel then
					local isVehicle = false
					for _, d in ipairs(hitModel:GetDescendants()) do
						if d:IsA("VehicleSeat") or d:IsA("Seat") then
							isVehicle = true
							break
						end
					end
					if isVehicle then
						local primary = hitModel.PrimaryPart
						if not primary then
							local biggest, biggestVol = nil, 0
							for _, d in ipairs(hitModel:GetDescendants()) do
								if d:IsA("BasePart") then
									local vol = d.Size.X * d.Size.Y * d.Size.Z
									if vol > biggestVol then biggest, biggestVol = d, vol end
								end
							end
							primary = biggest
						end
						if primary then
							cvfLaunchVehicle(primary, hrp and hrp.Position or Vector3.zero)
						end
					end
				end
			end
		end)
	end
end))

--================= TARGET SYSTEM =================
local TargetSystem = { selected = nil, cycleIndex = 0, pickMode = false, onClear = nil, onRefreshList = nil }

function TargetSystem.refreshList()
	local list = {}
	for _, p in ipairs(Players:GetPlayers()) do if p ~= player then table.insert(list, p) end end
	return list
end

function TargetSystem.select(p)
	if not p or not p:IsA("Player") then Core:logError("TargetSystem", "Target Unavailable") return false end
	TargetSystem.selected = p
	return true
end

function TargetSystem.clear()
	TargetSystem.selected = nil
	Core:logError("TargetSystem", "Target Cleared")
	if TargetSystem.onClear then pcall(TargetSystem.onClear) end
end

function TargetSystem.cycle()
	local list = TargetSystem.refreshList()
	if #list == 0 then return end
	TargetSystem.cycleIndex = (TargetSystem.cycleIndex % #list) + 1
	TargetSystem.select(list[TargetSystem.cycleIndex])
end

Core:track(Players.PlayerRemoving:Connect(function(p)
	if TargetSystem.selected == p then
		TargetSystem.selected = nil
		Core:logError("TargetSystem", "Hedef ayrildi")
		if TargetSystem.onClear then pcall(TargetSystem.onClear) end
	end
	if TargetSystem.onRefreshList then pcall(TargetSystem.onRefreshList) end
end))

Core:track(Players.PlayerAdded:Connect(function()
	if TargetSystem.onRefreshList then pcall(TargetSystem.onRefreshList) end
end))

--================= CAR -> TARGET =================
local CarToTarget = { active = false, power = 25000, trick = "Normal" }
local cttAttach, cttLV, cttConn
local trickOptions = {"Normal", "BarrelRoll", "Backflip", "Frontflip", "AirSpin"}

local function applyTrickSpin(targetHrp)
	local spin = Vector3.zero
	if CarToTarget.trick == "BarrelRoll" then spin = Vector3.new(0, 0, 15)
	elseif CarToTarget.trick == "Backflip" then spin = Vector3.new(15, 0, 0)
	elseif CarToTarget.trick == "Frontflip" then spin = Vector3.new(-15, 0, 0)
	elseif CarToTarget.trick == "AirSpin" then spin = Vector3.new(0, 15, 0) end
	if spin.Magnitude > 0 then targetHrp.AssemblyAngularVelocity = spin end
end

local function cttStop()
	CarToTarget.active = false
	if cttConn then cttConn:Disconnect() cttConn = nil end
	if cttLV then cttLV:Destroy() cttLV = nil end
	if cttAttach then cttAttach:Destroy() cttAttach = nil end
end

local function cttStart()
	local primary = VehicleModule.selectedPrimary
	if not primary then Core:logError("CarToTarget", "Once arac secmelisin") return false end
	if not TargetSystem.selected then Core:logError("CarToTarget", "Once hedef secmelisin") return false end
	cttStop()
	CarToTarget.active = true
	cttAttach = Instance.new("Attachment")
	cttAttach.Parent = primary
	cttLV = Instance.new("LinearVelocity")
	cttLV.Attachment0 = cttAttach
	cttLV.VelocityConstraintMode = Enum.VelocityConstraintMode.Vector
	cttLV.MaxForce = math.huge
	cttLV.Parent = primary

	cttConn = Core:track(RunService.Heartbeat:Connect(function()
		local p = VehicleModule.selectedPrimary
		local t = TargetSystem.selected
		if not p or not p.Parent then Core:logError("CarToTarget", "Vehicle Lost") cttStop() return end
		if not t or not t.Character then Core:logError("CarToTarget", "Target Unavailable") cttStop() return end
		local targetHrp = t.Character:FindFirstChild("HumanoidRootPart")
		if not targetHrp then return end
		local diff = targetHrp.Position - p.Position
		local dist = diff.Magnitude
		if dist > 6 then
			cttLV.VectorVelocity = diff.Unit * math.min(dist * 2, 150)
		else
			cttLV.VectorVelocity = Vector3.zero
			local ok = pcall(function()
				local randDir = Vector3.new(math.random(-100, 100), math.random(50, 100), math.random(-100, 100))
				targetHrp.AssemblyLinearVelocity = randDir.Unit * CarToTarget.power
				applyTrickSpin(targetHrp)
			end)
			if not ok then Core:logError("CarToTarget", "Fling Error") end
		end
	end))
	return true
end

--================= ROUTE SYSTEM =================
local RouteSystem = { points = {}, looping = false }
function RouteSystem.savePoint(slot) if hrp then RouteSystem.points[slot] = hrp.CFrame end end
function RouteSystem.goTo(slot)
	local cf = RouteSystem.points[slot]
	if not cf then Core:logError("RouteSystem", "Kayitli konum yok") return end
	if hrp then hrp.CFrame = cf end
end
function RouteSystem.toggleLoop(a, b)
	if RouteSystem.looping then RouteSystem.looping = false return end
	if not RouteSystem.points[a] or not RouteSystem.points[b] then
		Core:logError("RouteSystem", "Iki konum da kaydedilmeli")
		return
	end
	RouteSystem.looping = true
	task.spawn(function()
		local idx = 1
		while RouteSystem.looping and Core.running do
			local target = idx == 1 and RouteSystem.points[a] or RouteSystem.points[b]
			if hrp then hrp.CFrame = target end
			idx = idx == 1 and 2 or 1
			task.wait(3)
		end
	end)
end

--================= SMART SYSTEMS =================
local SmartSystems = { fps = 0, memory = 0, ping = 0 }
local fpsAccum, fpsCount = 0, 0
Core:track(RunService.RenderStepped:Connect(function(dt)
	fpsAccum += dt fpsCount += 1
	if fpsAccum >= 0.5 then SmartSystems.fps = math.floor(fpsCount / fpsAccum) fpsAccum, fpsCount = 0, 0 end
end))
Core:track(RunService.Heartbeat:Connect(function()
	local ok1, mem = pcall(function() return Stats:GetTotalMemoryUsageMb() end)
	if ok1 then SmartSystems.memory = math.floor(mem) end
	local ok2, pingVal = pcall(function() return Stats.Network.ServerStatsItem["Data Ping"]:GetValue() end)
	if ok2 then SmartSystems.ping = math.floor(pingVal) end
end))

local CONFIG_FILE = "VehicleMenuConfig.json"
local function getConfigTable()
	return {
		vcSpeed = VehicleControl.speed, vcSpin = VehicleControl.spin, vcSpinPower = VehicleControl.spinPower,
		vfSpeed = VehicleFly.speed, vfSensitivity = VehicleFly.sensitivity, vfVerticalBias = VehicleFly.verticalBias,
		cttPower = CarToTarget.power, cttTrick = CarToTarget.trick,
		wfPower = Walkfling.power, wfSpinPower = Walkfling.spinPower, wfProximityRange = Walkfling.proximityRange,
		vflPower = VehicleFling.power,
		cvfPower = ClickVehicleFling.power, cvfSpinPower = ClickVehicleFling.spinPower,
	}
end
local function saveConfig()
	if not writefile then return false end
	local ok, encoded = pcall(function() return HttpService:JSONEncode(getConfigTable()) end)
	if not ok then Core:logError("ConfigManager", encoded) return false end
	return pcall(function() writefile(CONFIG_FILE, encoded) end)
end
local function loadConfig()
	if not readfile or not isfile then return false end
	local ok0, exists = pcall(function() return isfile(CONFIG_FILE) end)
	if not ok0 or not exists then return false end
	local ok1, raw = pcall(function() return readfile(CONFIG_FILE) end)
	if not ok1 then return false end
	local ok2, data = pcall(function() return HttpService:JSONDecode(raw) end)
	if not ok2 then Core:logError("ConfigManager", "Config okunamadi") return false end
	VehicleControl.speed = data.vcSpeed or VehicleControl.speed
	VehicleControl.spin = data.vcSpin or false
	VehicleControl.spinPower = data.vcSpinPower or VehicleControl.spinPower
	VehicleFly.speed = data.vfSpeed or VehicleFly.speed
	VehicleFly.sensitivity = data.vfSensitivity or VehicleFly.sensitivity
	VehicleFly.verticalBias = data.vfVerticalBias or 0
	CarToTarget.power = data.cttPower or CarToTarget.power
	CarToTarget.trick = data.cttTrick or "Normal"
	Walkfling.power = data.wfPower or Walkfling.power
	Walkfling.spinPower = data.wfSpinPower or Walkfling.spinPower
	Walkfling.proximityRange = data.wfProximityRange or Walkfling.proximityRange
	VehicleFling.power = data.vflPower or VehicleFling.power
	ClickVehicleFling.power = data.cvfPower or ClickVehicleFling.power
	ClickVehicleFling.spinPower = data.cvfSpinPower or ClickVehicleFling.spinPower
	return true
end

--================= THEME =================
local THEME = {
	bg = Color3.fromRGB(244, 246, 250),
	card = Color3.fromRGB(255, 255, 255),
	accent = Color3.fromRGB(0, 102, 255),
	accentDark = Color3.fromRGB(0, 80, 210),
	accentSoft = Color3.fromRGB(232, 241, 255),
	text = Color3.fromRGB(22, 22, 38),
	subtext = Color3.fromRGB(138, 138, 158),
	danger = Color3.fromRGB(255, 74, 92),
	dangerSoft = Color3.fromRGB(255, 232, 236),
	success = Color3.fromRGB(0, 198, 88),
	successSoft = Color3.fromRGB(228, 250, 236),
	border = Color3.fromRGB(228, 230, 240),
	tabInactive = Color3.fromRGB(242, 243, 248),
}

local function makeRound(parent, radius)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius or 10)
	c.Parent = parent
	return c
end

local function makeStroke(parent, color, thickness)
	local s = Instance.new("UIStroke")
	s.Color = color or THEME.border
	s.Thickness = thickness or 1
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = parent
	return s
end

local function makeButton(parent, text, size, pos, bgColor, textColor)
	local b = Instance.new("TextButton")
	b.Size = size
	b.Position = pos
	b.BackgroundColor3 = bgColor or THEME.accent
	b.Text = text
	b.TextColor3 = textColor or Color3.fromRGB(255, 255, 255)
	b.Font = Enum.Font.GothamBold
	b.TextSize = 13
	b.AutoButtonColor = true
	b.Parent = parent
	makeRound(b, 12)
	return b
end

local function debounceClick(button, fn)
	local locked = false
	button.MouseButton1Click:Connect(function()
		if locked then return end
		locked = true
		fn()
		task.delay(0.15, function() locked = false end)
	end)
end

--================= GUI SETUP =================
local existing = player.PlayerGui:FindFirstChild("VehicleMenuGui")
if existing then existing:Destroy() end

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "VehicleMenuGui"
screenGui.ResetOnSpawn = false
screenGui.IgnoreGuiInset = true
screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
screenGui.Parent = player:WaitForChild("PlayerGui")
Core:trackInstance(screenGui)

local floatBtn = Instance.new("TextButton")
floatBtn.Size = UDim2.fromOffset(56, 56)
floatBtn.Position = UDim2.fromScale(0.05, 0.42)
floatBtn.BackgroundColor3 = THEME.accent
floatBtn.Text = "🚗"
floatBtn.Font = Enum.Font.GothamBold
floatBtn.TextSize = 24
floatBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
floatBtn.Active = true
floatBtn.Draggable = true
floatBtn.AutoButtonColor = false
floatBtn.Parent = screenGui
makeRound(floatBtn, 28)
makeStroke(floatBtn, Color3.fromRGB(255, 255, 255), 2)

local mainFrame = Instance.new("Frame")
mainFrame.Size = UDim2.fromOffset(340, 430)
mainFrame.Position = UDim2.fromScale(0.5, 0.5)
mainFrame.AnchorPoint = Vector2.new(0.5, 0.5)
mainFrame.BackgroundColor3 = THEME.bg
mainFrame.Active = true
mainFrame.Draggable = true
mainFrame.Visible = true
mainFrame.ClipsDescendants = true
mainFrame.Parent = screenGui
makeRound(mainFrame, 24)
makeStroke(mainFrame, THEME.border, 1)

local topBar = Instance.new("Frame")
topBar.Size = UDim2.new(1, 0, 0, 56)
topBar.BackgroundColor3 = THEME.card
topBar.BorderSizePixel = 0
topBar.Parent = mainFrame
makeRound(topBar, 24)
local topBarFlat = Instance.new("Frame")
topBarFlat.Size = UDim2.new(1, 0, 0, 28)
topBarFlat.Position = UDim2.new(0, 0, 1, -28)
topBarFlat.BackgroundColor3 = THEME.card
topBarFlat.BorderSizePixel = 0
topBarFlat.Parent = topBar

local iconCircle = Instance.new("Frame")
iconCircle.Size = UDim2.fromOffset(36, 36)
iconCircle.Position = UDim2.fromOffset(14, 10)
iconCircle.BackgroundColor3 = THEME.accentSoft
iconCircle.Parent = topBar
makeRound(iconCircle, 18)
local iconLabel = Instance.new("TextLabel")
iconLabel.Size = UDim2.new(1, 0, 1, 0)
iconLabel.BackgroundTransparency = 1
iconLabel.Text = "🚗"
iconLabel.TextSize = 20
iconLabel.Parent = iconCircle

local titleLabel = Instance.new("TextLabel")
titleLabel.Size = UDim2.new(1, -110, 0, 22)
titleLabel.Position = UDim2.fromOffset(58, 8)
titleLabel.BackgroundTransparency = 1
titleLabel.Text = "Vehicle Menu"
titleLabel.TextColor3 = THEME.text
titleLabel.Font = Enum.Font.GothamBold
titleLabel.TextSize = 16
titleLabel.TextXAlignment = Enum.TextXAlignment.Left
titleLabel.Parent = topBar

local subtitleLabel = Instance.new("TextLabel")
subtitleLabel.Size = UDim2.new(1, -110, 0, 16)
subtitleLabel.Position = UDim2.fromOffset(58, 30)
subtitleLabel.BackgroundTransparency = 1
subtitleLabel.Text = "v3.1"
subtitleLabel.TextColor3 = THEME.subtext
subtitleLabel.Font = Enum.Font.Gotham
subtitleLabel.TextSize = 10
subtitleLabel.TextXAlignment = Enum.TextXAlignment.Left
subtitleLabel.Parent = topBar

local minimizeBtn = Instance.new("TextButton")
minimizeBtn.Size = UDim2.fromOffset(36, 36)
minimizeBtn.Position = UDim2.new(1, -46, 0, 10)
minimizeBtn.BackgroundColor3 = THEME.accentSoft
minimizeBtn.Text = "—"
minimizeBtn.TextColor3 = THEME.accent
minimizeBtn.Font = Enum.Font.GothamBold
minimizeBtn.TextSize = 20
minimizeBtn.AutoButtonColor = false
minimizeBtn.Parent = topBar
makeRound(minimizeBtn, 18)

debounceClick(minimizeBtn, function() mainFrame.Visible = false end)
debounceClick(floatBtn, function() mainFrame.Visible = not mainFrame.Visible end)

local tabBar = Instance.new("Frame")
tabBar.Size = UDim2.new(1, -24, 0, 40)
tabBar.Position = UDim2.fromOffset(12, 64)
tabBar.BackgroundTransparency = 1
tabBar.Parent = mainFrame

local tabContainer = Instance.new("Frame")
tabContainer.Size = UDim2.new(1, 0, 1, 0)
tabContainer.BackgroundColor3 = THEME.tabInactive
tabContainer.Parent = tabBar
makeRound(tabContainer, 12)

local pageContainer = Instance.new("Frame")
pageContainer.Size = UDim2.new(1, -24, 1, -116)
pageContainer.Position = UDim2.fromOffset(12, 112)
pageContainer.BackgroundTransparency = 1
pageContainer.Parent = mainFrame

local tabNames = {"Main", "Target", "Car→Target", "Smart"}
local tabButtons, pages = {}, {}

local function showPage(name)
	for n, pg in pairs(pages) do pg.Visible = (n == name) end
	for n, btn in pairs(tabButtons) do
		btn.BackgroundColor3 = (n == name) and THEME.card or THEME.tabInactive
		btn.TextColor3 = (n == name) and THEME.accent or THEME.subtext
	end
end

for i, name in ipairs(tabNames) do
	local w = 1 / #tabNames
	local btn = Instance.new("TextButton")
	btn.Size = UDim2.new(w, -6, 1, -6)
	btn.Position = UDim2.new(w * (i - 1), 3, 0, 3)
	btn.BackgroundColor3 = THEME.tabInactive
	btn.Text = name
	btn.Font = Enum.Font.GothamBold
	btn.TextSize = 11
	btn.TextColor3 = THEME.subtext
	btn.AutoButtonColor = false
	btn.Parent = tabContainer
	makeRound(btn, 9)
	tabButtons[name] = btn

	local page = Instance.new("ScrollingFrame")
	page.Size = UDim2.new(1, 0, 1, 0)
	page.BackgroundTransparency = 1
	page.ScrollBarThickness = 4
	page.ScrollBarImageColor3 = THEME.accent
	page.CanvasSize = UDim2.new(0, 0, 0, 0)
	page.AutomaticCanvasSize = Enum.AutomaticSize.Y
	page.Visible = false
	page.Parent = pageContainer
	pages[name] = page

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 8)
	layout.Parent = page

	debounceClick(btn, function() showPage(name) end)
end
showPage("Main")

local function addSectionLabel(page, text, icon)
	local row = Instance.new("Frame")
	row.Size = UDim2.new(1, 0, 0, 24)
	row.BackgroundTransparency = 1
	row.Parent = page

	local bar = Instance.new("Frame")
	bar.Size = UDim2.fromOffset(3, 14)
	bar.Position = UDim2.fromOffset(2, 5)
	bar.BackgroundColor3 = THEME.accent
	bar.BorderSizePixel = 0
	bar.Parent = row
	makeRound(bar, 2)

	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.new(1, -12, 1, 0)
	lbl.Position = UDim2.fromOffset(12, 0)
	lbl.BackgroundTransparency = 1
	lbl.Text = (icon and (icon .. "  ") or "") .. text
	lbl.TextColor3 = THEME.text
	lbl.Font = Enum.Font.GothamBold
	lbl.TextSize = 11
	lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl.Parent = row
	return row
end

local function addToggleRow(page, label, onToggle, initial)
	local row = Instance.new("Frame")
	row.Size = UDim2.new(1, 0, 0, 48)
	row.BackgroundColor3 = THEME.card
	row.Parent = page
	makeRound(row, 14)
	makeStroke(row, THEME.border, 1)

	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.new(1, -100, 1, 0)
	lbl.Position = UDim2.fromOffset(14, 0)
	lbl.BackgroundTransparency = 1
	lbl.Text = label
	lbl.TextColor3 = THEME.text
	lbl.Font = Enum.Font.GothamMedium
	lbl.TextSize = 13
	lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl.Parent = row

	local btn = Instance.new("TextButton")
	btn.Size = UDim2.fromOffset(78, 30)
	btn.Position = UDim2.new(1, -88, 0.5, -15)
	btn.BackgroundColor3 = THEME.danger
	btn.Text = "KAPALI"
	btn.TextColor3 = Color3.fromRGB(255, 255, 255)
	btn.Font = Enum.Font.GothamBold
	btn.TextSize = 11
	btn.AutoButtonColor = false
	btn.Parent = row
	makeRound(btn, 15)

	local state = initial or false
	local function render()
		btn.Text = state and "AÇIK" or "KAPALI"
		btn.BackgroundColor3 = state and THEME.success or THEME.danger
	end
	render()

	debounceClick(btn, function()
		local wanted = not state
		local ok = Core:safeCall(label, function()
			local result = onToggle(wanted)
			if result == false then wanted = state end
		end)
		if ok then state = wanted end
		render()
	end)
	return btn, function(s) state = s render() end
end

local function addStepperRow(page, label, getVal, step, min, max, setVal)
	local row = Instance.new("Frame")
	row.Size = UDim2.new(1, 0, 0, 42)
	row.BackgroundColor3 = THEME.card
	row.Parent = page
	makeRound(row, 14)
	makeStroke(row, THEME.border, 1)

	local lbl = Instance.new("TextLabel")
	lbl.Size = UDim2.new(1, -90, 1, 0)
	lbl.Position = UDim2.fromOffset(14, 0)
	lbl.BackgroundTransparency = 1
	lbl.TextColor3 = THEME.text
	lbl.Font = Enum.Font.GothamMedium
	lbl.TextSize = 12
	lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl.Text = label .. ": " .. tostring(getVal())
	lbl.Parent = row

	local minus = Instance.new("TextButton")
	minus.Size = UDim2.fromOffset(32, 30)
	minus.Position = UDim2.new(1, -76, 0.5, -15)
	minus.BackgroundColor3 = THEME.accentSoft
	minus.Text = "−"
	minus.TextColor3 = THEME.accent
	minus.Font = Enum.Font.GothamBold
	minus.TextSize = 18
	minus.AutoButtonColor = false
	minus.Parent = row
	makeRound(minus, 8)

	local plus = Instance.new("TextButton")
	plus.Size = UDim2.fromOffset(32, 30)
	plus.Position = UDim2.new(1, -40, 0.5, -15)
	plus.BackgroundColor3 = THEME.accent
	plus.Text = "+"
	plus.TextColor3 = Color3.fromRGB(255, 255, 255)
	plus.Font = Enum.Font.GothamBold
	plus.TextSize = 18
	plus.AutoButtonColor = false
	plus.Parent = row
	makeRound(plus, 8)

	debounceClick(minus, function() setVal(math.max(min, getVal() - step)) lbl.Text = label .. ": " .. tostring(getVal()) end)
	debounceClick(plus, function() setVal(math.min(max, getVal() + step)) lbl.Text = label .. ": " .. tostring(getVal()) end)
end

--================= MINI FLY PANEL =================
local flyPanel = Instance.new("Frame")
flyPanel.Size = UDim2.fromOffset(180, 180)
flyPanel.Position = UDim2.fromScale(0.5, 0.87)
flyPanel.AnchorPoint = Vector2.new(0.5, 0.5)
flyPanel.BackgroundColor3 = THEME.card
flyPanel.BackgroundTransparency = 0.05
flyPanel.Active = true
flyPanel.Draggable = true
flyPanel.Visible = false
flyPanel.Parent = screenGui
Core:trackInstance(flyPanel)
makeRound(flyPanel, 22)
makeStroke(flyPanel, THEME.border, 1)

local flyTitle = Instance.new("TextLabel")
flyTitle.Size = UDim2.new(1, 0, 0, 20)
flyTitle.Position = UDim2.fromOffset(0, 6)
flyTitle.BackgroundTransparency = 1
flyTitle.Text = "FLY CONTROL"
flyTitle.Font = Enum.Font.GothamBold
flyTitle.TextSize = 10
flyTitle.TextColor3 = THEME.subtext
flyTitle.Parent = flyPanel

local function dirButton(sym, pos, bgColor, textColor)
	local b = Instance.new("TextButton")
	b.Size = UDim2.fromOffset(44, 44)
	b.Position = pos
	b.BackgroundColor3 = bgColor or THEME.accent
	b.Text = sym
	b.Font = Enum.Font.GothamBold
	b.TextSize = 16
	b.TextColor3 = textColor or Color3.fromRGB(255, 255, 255)
	b.AutoButtonColor = false
	b.Parent = flyPanel
	makeRound(b, 22)
	return b
end

local upB = dirButton("▲", UDim2.fromOffset(68, 24))
local leftB = dirButton("◀", UDim2.fromOffset(20, 68))
local centerB = dirButton("✈", UDim2.fromOffset(68, 68), THEME.accentSoft, THEME.accent)
centerB.Active = false
local rightB = dirButton("▶", UDim2.fromOffset(116, 68))
local downB = dirButton("▼", UDim2.fromOffset(68, 112))
local vUpB = dirButton("⤒", UDim2.fromOffset(20, 112), THEME.successSoft, THEME.success)
vUpB.TextSize = 18
local vDownB = dirButton("⤓", UDim2.fromOffset(116, 112), THEME.dangerSoft, THEME.danger)
vDownB.TextSize = 18

local function bindHold(btn, onDown, onUp)
	Core:track(btn.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then onDown() end
	end))
	Core:track(btn.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then onUp() end
	end))
end

bindHold(upB, function() vfInput.forward = true end, function() vfInput.forward = false end)
bindHold(downB, function() vfInput.backward = true end, function() vfInput.backward = false end)
bindHold(leftB, function() vfInput.left = true end, function() vfInput.left = false end)
bindHold(rightB, function() vfInput.right = true end, function() vfInput.right = false end)
bindHold(vUpB, function() vfInput.up = true end, function() vfInput.up = false end)
bindHold(vDownB, function() vfInput.down = true end, function() vfInput.down = false end)

--================= MAIN PAGE =================
addSectionLabel(pages["Main"], "ARAÇ", "🚗")

local vehicleStatusLabel = Instance.new("TextLabel")
vehicleStatusLabel.Size = UDim2.new(1, 0, 0, 18)
vehicleStatusLabel.BackgroundTransparency = 1
vehicleStatusLabel.Text = "Seçili Araç: Yok"
vehicleStatusLabel.TextColor3 = THEME.subtext
vehicleStatusLabel.Font = Enum.Font.Gotham
vehicleStatusLabel.TextSize = 11
vehicleStatusLabel.TextXAlignment = Enum.TextXAlignment.Left
vehicleStatusLabel.Parent = pages["Main"]

local finderBtn = makeButton(pages["Main"], "🔍 Yakındaki Araçları Bul", UDim2.new(1, 0, 0, 38), UDim2.fromOffset(0, 0))
local finderResultsFrame = Instance.new("Frame")
finderResultsFrame.Size = UDim2.new(1, 0, 0, 0)
finderResultsFrame.AutomaticSize = Enum.AutomaticSize.Y
finderResultsFrame.BackgroundTransparency = 1
finderResultsFrame.Parent = pages["Main"]
local finderLayout = Instance.new("UIListLayout")
finderLayout.Padding = UDim.new(0, 6)
finderLayout.Parent = finderResultsFrame

debounceClick(finderBtn, function()
	Core:safeCall("VehicleFinder", function()
		for _, child in ipairs(finderResultsFrame:GetChildren()) do
			if child:IsA("TextButton") then child:Destroy() end
		end
		local results = VehicleModule.scanNearby(200)
		if #results == 0 then
			Core:logError("VehicleFinder", "Yakinda arac bulunamadi")
		end
		for i, r in ipairs(results) do
			if i > 5 then break end
			if isVehicleSeat(r.seat) and r.primary and r.primary.Parent then
				local b = makeButton(finderResultsFrame, string.format("%s  •  %.0f stud", r.seat.Name, r.distance), UDim2.new(1, 0, 0, 34), UDim2.fromOffset(0, 0), THEME.accentSoft, THEME.accent)
				debounceClick(b, function()
					Core:safeCall("VehicleSelect", function()
						if VehicleModule.select(r.seat) then
							if VehicleFling.active then vehFlingRehook() end
						end
					end)
				end)
			end
		end
	end)
end)

addSectionLabel(pages["Main"], "UÇUŞ / KONTROL", "✈")

addToggleRow(pages["Main"], "Vehicle Fly", function(state)
	if state then
		local ok = vfStart()
		flyPanel.Visible = ok
		return ok
	else
		vfStop()
		flyPanel.Visible = false
		return true
	end
end)

addStepperRow(pages["Main"], "Fly Hızı (Max 10k)", function() return VehicleFly.speed end, 500, 100, VehicleFly.MAX_SPEED, function(v) VehicleFly.speed = v end)
addStepperRow(pages["Main"], "Hassasiyet", function() return VehicleFly.sensitivity end, 1, 1, 10, function(v) VehicleFly.sensitivity = v end)
addStepperRow(pages["Main"], "Dikey Eğilim", function() return VehicleFly.verticalBias end, 5, -50, 50, function(v) VehicleFly.verticalBias = v end)

addToggleRow(pages["Main"], "Vehicle Control", function(state)
	if state then vcStart() else vcStop() end
	return true
end)

addToggleRow(pages["Main"], "Vehicle Spin", function(state)
	VehicleControl.spin = state
	return true
end)

addToggleRow(pages["Main"], "Vehicle Hover", function(state)
	VehicleControl.hover = state
	if state then
		local p = VehicleModule.selectedPrimary
		VehicleControl.hoverY = p and p.Position.Y or 0
	end
	return true
end)

addStepperRow(pages["Main"], "Araç Hızı", function() return VehicleControl.speed end, 10, 10, 300, function(v) VehicleControl.speed = v end)
addStepperRow(pages["Main"], "Spin Gücü", function() return VehicleControl.spinPower end, 1, 1, 50, function(v) VehicleControl.spinPower = v end)

local brakeBtn = makeButton(pages["Main"], "🛑 Fren (Aracı Durdur)", UDim2.new(1, 0, 0, 38), UDim2.fromOffset(0, 0), THEME.accentSoft, THEME.accent)
debounceClick(brakeBtn, function()
	Core:safeCall("VehicleBrake", vcBrake)
end)

addSectionLabel(pages["Main"], "FIRLATMA (FLING)", "💥")

addToggleRow(pages["Main"], "Walkfling (Duvardan Geç)", function(state)
	if state then wfStart() else wfStop() end
	return true
end)
addStepperRow(pages["Main"], "Walkfling Gücü", function() return Walkfling.power end, 2500, 1000, 100000, function(v) Walkfling.power = v end)
addStepperRow(pages["Main"], "Walkfling Spin", function() return Walkfling.spinPower end, 10, 0, 300, function(v) Walkfling.spinPower = v end)
addStepperRow(pages["Main"], "Walkfling Menzil", function() return Walkfling.proximityRange end, 1, 2, 20, function(v) Walkfling.proximityRange = v end)

addToggleRow(pages["Main"], "Vehicle Fling (Araca Değen Uçar)", function(state)
	if state then return vfl_Start() else vfl_Stop() return true end
end)
addStepperRow(pages["Main"], "Vehicle Fling Gücü", function() return VehicleFling.power end, 2500, 1000, 100000, function(v) VehicleFling.power = v end)

addToggleRow(pages["Main"], "Click Vehicle Fling (Tıkla Fırlat)", function(state)
	ClickVehicleFling.active = state
	return true
end)
addStepperRow(pages["Main"], "Click Fling Gücü", function() return ClickVehicleFling.power end, 2500, 1000, 100000, function(v) ClickVehicleFling.power = v end)
addStepperRow(pages["Main"], "Click Fling Spin", function() return ClickVehicleFling.spinPower end, 5, 0, 100, function(v) ClickVehicleFling.spinPower = v end)

addSectionLabel(pages["Main"], "ARAÇ EYLEMLERİ", "⚙")

local recoveryBtn = makeButton(pages["Main"], "🔧 Aracı Doğrult", UDim2.new(1, 0, 0, 38), UDim2.fromOffset(0, 0), THEME.accentSoft, THEME.accent)
debounceClick(recoveryBtn, function()
	Core:safeCall("VehicleRecovery", function()
		local p = VehicleModule.selectedPrimary
		if not p then Core:logError("VehicleRecovery", "Arac secili degil") return end
		local _, yaw, _ = p.CFrame:ToOrientation()
		p.CFrame = CFrame.new(p.Position + Vector3.new(0, 3, 0)) * CFrame.Angles(0, yaw, 0)
		p.AssemblyAngularVelocity = Vector3.zero
		p.AssemblyLinearVelocity = Vector3.zero
	end)
end)

local exitBtn = makeButton(pages["Main"], "🚪 Araçtan Çık", UDim2.new(1, 0, 0, 38), UDim2.fromOffset(0, 0), THEME.accentSoft, THEME.accent)
debounceClick(exitBtn, function()
	Core:safeCall("VehicleExit", function() if humanoid then humanoid.Sit = false end end)
end)

local estopBtn = makeButton(pages["Main"], "⛔ ACİL DURDUR", UDim2.new(1, 0, 0, 42), UDim2.fromOffset(0, 0), THEME.danger)
debounceClick(estopBtn, function()
	Core:safeCall("EmergencyStop", function()
		vfStop() vcStop() cttStop() vfl_Stop() wfStop()
		ClickVehicleFling.active = false
		flyPanel.Visible = false
		local p = VehicleModule.selectedPrimary
		if p and p.Parent then
			p.AssemblyLinearVelocity = Vector3.zero
			p.AssemblyAngularVelocity = Vector3.zero
		end
	end)
end)

--================= TARGET PAGE =================
addSectionLabel(pages["Target"], "HEDEF SEÇİMİ", "🎯")

local searchBox = Instance.new("TextBox")
searchBox.Size = UDim2.new(1, 0, 0, 38)
searchBox.PlaceholderText = "🔎 Oyuncu ara..."
searchBox.BackgroundColor3 = THEME.card
searchBox.Font = Enum.Font.Gotham
searchBox.TextSize = 13
searchBox.TextColor3 = THEME.text
searchBox.PlaceholderColor3 = THEME.subtext
searchBox.ClearTextOnFocus = false
searchBox.Parent = pages["Target"]
makeRound(searchBox, 12)
makeStroke(searchBox, THEME.border, 1)

local selectedLabel = Instance.new("TextLabel")
selectedLabel.Size = UDim2.new(1, 0, 0, 22)
selectedLabel.BackgroundTransparency = 1
selectedLabel.Text = "Seçili Hedef: Yok"
selectedLabel.TextColor3 = THEME.text
selectedLabel.Font = Enum.Font.GothamBold
selectedLabel.TextSize = 12
selectedLabel.TextXAlignment = Enum.TextXAlignment.Left
selectedLabel.Parent = pages["Target"]

TargetSystem.onClear = function()
	if selectedLabel then selectedLabel.Text = "Seçili Hedef: Yok" end
end

local targetListFrame = Instance.new("Frame")
targetListFrame.Size = UDim2.new(1, 0, 0, 0)
targetListFrame.AutomaticSize = Enum.AutomaticSize.Y
targetListFrame.BackgroundTransparency = 1
targetListFrame.Parent = pages["Target"]
local tLayout = Instance.new("UIListLayout")
tLayout.Padding = UDim.new(0, 6)
tLayout.Parent = targetListFrame

local function refreshTargetList(filter)
	for _, child in ipairs(targetListFrame:GetChildren()) do
		if child:IsA("TextButton") then child:Destroy() end
	end
	for _, p in ipairs(TargetSystem.refreshList()) do
		if not filter or filter == "" or p.Name:lower():find(filter:lower(), 1, true) then
			local b = makeButton(targetListFrame, p.Name, UDim2.new(1, 0, 0, 34), UDim2.fromOffset(0, 0), THEME.accentSoft, THEME.accent)
			debounceClick(b, function()
				Core:safeCall("TargetSelect", function()
					TargetSystem.select(p)
					selectedLabel.Text = "Seçili Hedef: " .. p.Name
				end)
			end)
		end
	end
end

TargetSystem.onRefreshList = function() refreshTargetList(searchBox.Text) end

Core:track(searchBox:GetPropertyChangedSignal("Text"):Connect(function() refreshTargetList(searchBox.Text) end))
refreshTargetList()

local cycleBtn = makeButton(pages["Target"], "🔁 Sonraki Hedef", UDim2.new(1, 0, 0, 40), UDim2.fromOffset(0, 0))
debounceClick(cycleBtn, function()
	Core:safeCall("TargetCycle", function()
		TargetSystem.cycle()
		selectedLabel.Text = "Seçili Hedef: " .. (TargetSystem.selected and TargetSystem.selected.Name or "Yok")
	end)
end)

local pickBtn = makeButton(pages["Target"], "👆 Tıklayarak Seç", UDim2.new(1, 0, 0, 40), UDim2.fromOffset(0, 0), THEME.success)
debounceClick(pickBtn, function() TargetSystem.pickMode = true end)

local clearTargetBtn = makeButton(pages["Target"], "✖ Hedefi Temizle", UDim2.new(1, 0, 0, 40), UDim2.fromOffset(0, 0), THEME.danger)
debounceClick(clearTargetBtn, function()
	Core:safeCall("TargetClear", function()
		TargetSystem.clear()
		selectedLabel.Text = "Seçili Hedef: Yok"
	end)
end)

Core:track(UserInputService.InputBegan:Connect(function(input, processed)
	if processed or not TargetSystem.pickMode then return end
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		Core:safeCall("TargetPick", function()
			local cam = workspace.CurrentCamera
			if not cam then
				TargetSystem.pickMode = false
				return
			end
			local pos = input.Position
			local ray = cam:ViewportPointToRay(pos.X, pos.Y)
			local params = RaycastParams.new()
			params.FilterType = Enum.RaycastFilterType.Exclude
			params.FilterDescendantsInstances = {character}
			local result = workspace:Raycast(ray.Origin, ray.Direction * 500, params)
			if result and result.Instance then
				local hitModel = result.Instance:FindFirstAncestorOfClass("Model")
				local hitPlayer = hitModel and Players:GetPlayerFromCharacter(hitModel)
				if hitPlayer and hitPlayer ~= player then
					TargetSystem.select(hitPlayer)
					selectedLabel.Text = "Seçili Hedef: " .. hitPlayer.Name
				end
			end
			TargetSystem.pickMode = false
		end)
	end
end))

--================= CAR -> TARGET PAGE =================
addSectionLabel(pages["Car→Target"], "ARAÇ → HEDEF", "🚗")

local cttVehicleLabel = Instance.new("TextLabel")
cttVehicleLabel.Size = UDim2.new(1, 0, 0, 20)
cttVehicleLabel.BackgroundTransparency = 1
cttVehicleLabel.Text = "Seçili Araç: Yok"
cttVehicleLabel.TextColor3 = THEME.subtext
cttVehicleLabel.Font = Enum.Font.Gotham
cttVehicleLabel.TextSize = 11
cttVehicleLabel.TextXAlignment = Enum.TextXAlignment.Left
cttVehicleLabel.Parent = pages["Car→Target"]

local cttTargetLabel = cttVehicleLabel:Clone()
cttTargetLabel.Text = "Seçili Hedef: Yok"
cttTargetLabel.Parent = pages["Car→Target"]

local trickIndex = 1
local trickBtn = makeButton(pages["Car→Target"], "🌀 Trick: Normal", UDim2.new(1, 0, 0, 40), UDim2.fromOffset(0, 0), THEME.accentSoft, THEME.accent)
debounceClick(trickBtn, function()
	trickIndex = (trickIndex % #trickOptions) + 1
	CarToTarget.trick = trickOptions[trickIndex]
	trickBtn.Text = "🌀 Trick: " .. CarToTarget.trick
end)

addStepperRow(pages["Car→Target"], "Fling Gücü", function() return CarToTarget.power end, 2500, 1000, 100000, function(v) CarToTarget.power = v end)

local cttToggleBtn = addToggleRow(pages["Car→Target"], "Fly Car to Target", function(state)
	if state then return cttStart() else cttStop() return true end
end)

addSectionLabel(pages["Car→Target"], "ROTA SİSTEMİ", "🗺")

local savePos1 = makeButton(pages["Car→Target"], "📍 Konum 1 Kaydet", UDim2.new(1, 0, 0, 36), UDim2.fromOffset(0, 0), THEME.accentSoft, THEME.accent)
local savePos2 = makeButton(pages["Car→Target"], "📍 Konum 2 Kaydet", UDim2.new(1, 0, 0, 36), UDim2.fromOffset(0, 0), THEME.accentSoft, THEME.accent)
local goto1 = makeButton(pages["Car→Target"], "➡ Konum 1'e Git", UDim2.new(1, 0, 0, 36), UDim2.fromOffset(0, 0))
local goto2 = makeButton(pages["Car→Target"], "➡ Konum 2'ye Git", UDim2.new(1, 0, 0, 36), UDim2.fromOffset(0, 0))
local loopBtn = makeButton(pages["Car→Target"], "🔄 Rota Loop: KAPALI", UDim2.new(1, 0, 0, 40), UDim2.fromOffset(0, 0), THEME.danger)

debounceClick(savePos1, function() Core:safeCall("Route", function() RouteSystem.savePoint(1) end) end)
debounceClick(savePos2, function() Core:safeCall("Route", function() RouteSystem.savePoint(2) end) end)
debounceClick(goto1, function() Core:safeCall("Route", function() RouteSystem.goTo(1) end) end)
debounceClick(goto2, function() Core:safeCall("Route", function() RouteSystem.goTo(2) end) end)
debounceClick(loopBtn, function()
	Core:safeCall("RouteLoop", function()
		RouteSystem.toggleLoop(1, 2)
		loopBtn.Text = "🔄 Rota Loop: " .. (RouteSystem.looping and "AÇIK" or "KAPALI")
		loopBtn.BackgroundColor3 = RouteSystem.looping and THEME.success or THEME.danger
	end)
end)

--================= SMART PAGE =================
addSectionLabel(pages["Smart"], "SİSTEM DURUMU", "📊")

local fpsLabel = Instance.new("TextLabel")
fpsLabel.Size = UDim2.new(1, 0, 0, 22)
fpsLabel.BackgroundTransparency = 1
fpsLabel.TextColor3 = THEME.text
fpsLabel.Font = Enum.Font.GothamMedium
fpsLabel.TextSize = 12
fpsLabel.TextXAlignment = Enum.TextXAlignment.Left
fpsLabel.Parent = pages["Smart"]
local memLabel = fpsLabel:Clone() memLabel.Parent = pages["Smart"]
local pingLabel = fpsLabel:Clone() pingLabel.Parent = pages["Smart"]
local diagLabel = fpsLabel:Clone() diagLabel.Parent = pages["Smart"]

local autoSaveOn = false
local autoSaveBtn = makeButton(pages["Smart"], "💾 Auto Save: KAPALI", UDim2.new(1, 0, 0, 40), UDim2.fromOffset(0, 0), THEME.danger)
debounceClick(autoSaveBtn, function()
	autoSaveOn = not autoSaveOn
	autoSaveBtn.Text = "💾 Auto Save: " .. (autoSaveOn and "AÇIK" or "KAPALI")
	autoSaveBtn.BackgroundColor3 = autoSaveOn and THEME.success or THEME.danger
end)

task.spawn(function()
	while Core.running do
		task.wait(30)
		if autoSaveOn then Core:safeCall("AutoSave", saveConfig) end
	end
end)

local saveBtn = makeButton(pages["Smart"], "💾 Şimdi Kaydet", UDim2.new(1, 0, 0, 40), UDim2.fromOffset(0, 0), THEME.accentSoft, THEME.accent)
debounceClick(saveBtn, function()
	Core:safeCall("ConfigManager", function()
		local ok = saveConfig()
		Core:logError("ConfigManager", ok and "Kaydedildi" or "writefile desteklenmiyor")
	end)
end)

local loadBtn = makeButton(pages["Smart"], "📂 Konfigürasyonu Yükle", UDim2.new(1, 0, 0, 40), UDim2.fromOffset(0, 0), THEME.accentSoft, THEME.accent)
debounceClick(loadBtn, function()
	Core:safeCall("ConfigManager", function()
		local ok = loadConfig()
		Core:logError("ConfigManager", ok and "Yuklendi" or "Kayitli config bulunamadi")
	end)
end)

local errorListFrame = Instance.new("Frame")
errorListFrame.Size = UDim2.new(1, 0, 0, 0)
errorListFrame.AutomaticSize = Enum.AutomaticSize.Y
errorListFrame.BackgroundColor3 = THEME.card
errorListFrame.Parent = pages["Smart"]
makeRound(errorListFrame, 12)
makeStroke(errorListFrame, THEME.border, 1)
local errLayout = Instance.new("UIListLayout")
errLayout.Padding = UDim.new(0, 2)
errLayout.Parent = errorListFrame

Core.onError = function(entry)
	local row = Instance.new("TextButton")
	row.Size = UDim2.new(1, 0, 0, 32)
	row.BackgroundTransparency = 1
	row.Text = string.format("[%s] %s: %s", entry.time, entry.source, entry.message)
	row.TextWrapped = true
	row.TextSize = 10
	row.Font = Enum.Font.Gotham
	row.TextColor3 = THEME.danger
	row.TextXAlignment = Enum.TextXAlignment.Left
	row.Parent = errorListFrame
	row.MouseButton1Click:Connect(function()
		if setclipboard then pcall(setclipboard, entry.source .. ": " .. entry.message) end
	end)
end

local stopBtn = makeButton(pages["Smart"], "⛔ STOP & CLEANUP", UDim2.new(1, 0, 0, 44), UDim2.fromOffset(0, 0), THEME.danger)
debounceClick(stopBtn, function()
	Core:safeCall("Cleanup", function()
		Core.running = false
		vfStop() vcStop() cttStop() vfl_Stop() wfStop()
		ClickVehicleFling.active = false
		RouteSystem.looping = false
		Core:cleanupAll()
	end)
end)

Core:track(RunService.Heartbeat:Connect(function()
	local vOk = VehicleModule.selectedPrimary and VehicleModule.selectedPrimary.Parent
	local vName = vOk and VehicleModule.selected.Name or "Yok"
	if vehicleStatusLabel then vehicleStatusLabel.Text = "Seçili Araç: " .. vName end
	if cttVehicleLabel then cttVehicleLabel.Text = "Seçili Araç: " .. vName end
	local tName = TargetSystem.selected and TargetSystem.selected.Name or "Yok"
	if cttTargetLabel then cttTargetLabel.Text = "Seçili Hedef: " .. tName end
	if fpsLabel then
		fpsLabel.Text = "📊 FPS: " .. SmartSystems.fps
		memLabel.Text = "💾 Bellek: " .. SmartSystems.memory .. " MB"
		pingLabel.Text = "📶 Ping: " .. SmartSystems.ping .. " ms"
		diagLabel.Text = string.format("🔧 Bağlantı: %d | Nesne: %d | Hata: %d", #Core.connections, #Core.instances, #Core.errors)
	end
end))

--================= KEYBIND =================
Core:track(UserInputService.InputBegan:Connect(function(input, processed)
	if processed then return end
	if input.KeyCode == Enum.KeyCode.K then
		mainFrame.Visible = not mainFrame.Visible
	end
end))

if UserInputService.TouchEnabled then
	mainFrame.Visible = true
end
