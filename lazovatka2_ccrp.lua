-- Единый ESP + Авто-баллистика (!сбрось бомбу!) для Lazovatka 2 (Arceus X Neo)
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local CoreGui = game:GetService("CoreGui")
local UserInputService = game:GetService("UserInputService")

local localPlayer = Players.LocalPlayer
local SEARCH_ROOT = Workspace
local Camera = Workspace.CurrentCamera

-- Калибровка масштаба: 1 stud ≈ 0.28 m => * 1.008 для km/h
local STUDS_TO_METERS = 0.28
local SHOW_STUDS_IN_PARENTHESES = false

-- Тайминги оповещения и очистки невзорвавшихся боеприпасов
local ALERT_HOLD_TIME = 3.0
local DUD_TIMEOUT = 30.0
local DUD_HEIGHT_TOLERANCE = 0.6

-- Твои ориентиры скоростей (в km/h)
local BOMB_MIN_KMH, BOMB_MAX_KMH = 350, 450
local ROCKET_MIN_KMH, ROCKET_MAX_KMH = 700, 900

local TARGET_KEYS = {
	"ballisticrocketm",
	"ballisticrocket",
	"banderol",
	"x101",
	"h1",
	"s8000",
	"58000",
	"kab500kr",
	"kab500",
	"fab3000",
	"fab500",
	"umpk",
}

local ROCKET_KEYS = {
	ballisticrocketm = true,
	ballisticrocket = true,
	banderol = true,
	x101 = true,
	h1 = true,
	s8000 = true,
	["58000"] = true,
}

local COLORS = {
	ballisticrocketm = Color3.fromRGB(255, 60, 130),
	ballisticrocket = Color3.fromRGB(255, 60, 130),
	banderol = Color3.fromRGB(60, 235, 195),
	x101 = Color3.fromRGB(255, 70, 70),
	h1 = Color3.fromRGB(255, 70, 70),
	s8000 = Color3.fromRGB(255, 165, 40),
	["58000"] = Color3.fromRGB(255, 165, 40),
	kab500kr = Color3.fromRGB(190, 110, 255),
	kab500 = Color3.fromRGB(190, 110, 255),
	fab3000 = Color3.fromRGB(255, 110, 35),
	fab500 = Color3.fromRGB(255, 220, 60),
	umpk = Color3.fromRGB(80, 200, 255),
}

local DISPLAY_NAMES = {
	ballisticrocketm = "BallisticRocketM",
	ballisticrocket = "BallisticRocket",
	banderol = "Banderol",
	x101 = "X-101",
	h1 = "H1",
	s8000 = "S8000",
	["58000"] = "S8000",
	kab500kr = "KAB-500KR",
	kab500 = "KAB-500",
	fab3000 = "FAB-3000",
	fab500 = "FAB-500",
	umpk = "UMPK",
}

local function getGuiParent()
	local ok, hui = pcall(function()
		return gethui and gethui()
	end)
	if ok and hui then
		return hui
	end
	return CoreGui
end

local parentGui = getGuiParent()

local visualFolder = parentGui:FindFirstChild("NeoMunitionESP")
if visualFolder then visualFolder:Destroy() end
visualFolder = Instance.new("Folder")
visualFolder.Name = "NeoMunitionESP"
visualFolder.Parent = parentGui

local oldUi = parentGui:FindFirstChild("NeoEspToggleGui")
if oldUi then oldUi:Destroy() end

local espEnabled = true
local tracked = {}
local pending = {}
local ignoredDuds = setmetatable({}, { __mode = "k" })

local lastDropInfo = {
	key = nil,
	kind = "BOMB",
	speedSts = 0,
	time = 0,
}

local alertUntil = 0
local alertTag = "BOMB"

-- ===== UI =====
local uiGui = Instance.new("ScreenGui")
uiGui.Name = "NeoEspToggleGui"
uiGui.ResetOnSpawn = false
uiGui.Parent = parentGui

local function makeBtn(name, text, yPos, color)
	local btn = Instance.new("TextButton")
	btn.Name = name
	btn.Size = UDim2.fromOffset(124, 34)
	btn.Position = UDim2.fromOffset(16, yPos)
	btn.BackgroundColor3 = color
	btn.TextColor3 = Color3.fromRGB(255, 255, 255)
	btn.Font = Enum.Font.GothamBold
	btn.TextSize = 12
	btn.Text = text
	btn.Parent = uiGui

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = btn

	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(255, 255, 255)
	stroke.Transparency = 0.75
	stroke.Thickness = 1
	stroke.Parent = btn
	return btn
end

local toggleBtn = makeBtn("ToggleButton", "ESP: ON", 140, Color3.fromRGB(28, 130, 72))
local targetBtn = makeBtn("SetTargetButton", "SET TARGET", 180, Color3.fromRGB(45, 55, 85))

local alertLabel = Instance.new("TextLabel")
alertLabel.Name = "DropAlertLabel"
alertLabel.Size = UDim2.new(0, 460, 0, 64)
alertLabel.Position = UDim2.new(0.5, -230, 0.08, 0)
alertLabel.BackgroundColor3 = Color3.fromRGB(200, 30, 30)
alertLabel.BackgroundTransparency = 0.18
alertLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
alertLabel.Font = Enum.Font.GothamBlack
alertLabel.TextSize = 30
alertLabel.Text = "!сбрось бомбу!"
alertLabel.Visible = false
alertLabel.Parent = uiGui

local alertCorner = Instance.new("UICorner")
alertCorner.CornerRadius = UDim.new(0, 12)
alertCorner.Parent = alertLabel

-- ===== Цель и метка CCRP с надписью КРН =====
local targetPos = nil
local targetMarker = nil
local targetBillboard = nil
local targetLabel = nil

local function ensureTargetMarker()
	if not targetMarker then
		targetMarker = Instance.new("Part")
		targetMarker.Name = "CCRP_TargetMarker"
		targetMarker.Anchored = true
		targetMarker.CanCollide = false
		targetMarker.Size = Vector3.new(8, 8, 8)
		targetMarker.Shape = Enum.PartType.Ball
		targetMarker.Material = Enum.Material.Neon
		targetMarker.Color = Color3.fromRGB(255, 220, 40)
		targetMarker.Transparency = 0.35
		targetMarker.Parent = visualFolder
	end

	if not targetBillboard then
		targetBillboard = Instance.new("BillboardGui")
		targetBillboard.Name = "CCRP_TargetInfo"
		targetBillboard.Adornee = targetMarker
		targetBillboard.Size = UDim2.fromOffset(250, 68)
		targetBillboard.StudsOffset = Vector3.new(0, 9, 0)
		targetBillboard.AlwaysOnTop = true
		targetBillboard.Parent = visualFolder

		targetLabel = Instance.new("TextLabel")
		targetLabel.Size = UDim2.fromScale(1, 1)
		targetLabel.BackgroundColor3 = Color3.fromRGB(16, 18, 24)
		targetLabel.BackgroundTransparency = 0.2
		targetLabel.TextColor3 = Color3.fromRGB(255, 230, 90)
		targetLabel.Font = Enum.Font.Code
		targetLabel.TextSize = 12
		targetLabel.TextWrapped = true
		targetLabel.Text = "КРН: --\nДо сброса: -- м"
		targetLabel.Parent = targetBillboard

		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 6)
		corner.Parent = targetLabel
	end
end

local function updateTargetMarker(pos)
	ensureTargetMarker()
	targetMarker.Position = pos
	targetMarker.Transparency = espEnabled and 0.35 or 1
	if targetBillboard then
		targetBillboard.Enabled = espEnabled
	end
end

-- Перетаскивание кнопки ESP: ON/OFF (тач + мышь)
do
	local dragging, dragStart, startPos, moved = false, nil, nil, false

	toggleBtn.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			moved = false
			dragStart = input.Position
			startPos = toggleBtn.Position
		end
	end)

	toggleBtn.InputChanged:Connect(function(input)
		if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
			local delta = input.Position - dragStart
			if delta.Magnitude > 6 then moved = true end
			toggleBtn.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
		end
	end)

	UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = false
		end
	end)

	local function setVisualsVisible(state)
		for inst, data in pairs(tracked) do
			if inst and inst.Parent then
				data.box.Visible = state
				data.gui.Enabled = state
				if state then
					data.lastPos = inst:IsA("Model") and inst:GetPivot().Position or data.lastPos
					data.lastTime = os.clock()
					data.smoothSpeed = 0
					data.stuckAnchorY = data.lastPos.Y
					data.stuckSince = os.clock()
				end
			end
		end
		if targetMarker and targetPos then
			targetMarker.Transparency = state and 0.35 or 1
		end
		if targetBillboard and targetPos then
			targetBillboard.Enabled = state
		end
	end

	toggleBtn.MouseButton1Click:Connect(function()
		if moved then return end
		espEnabled = not espEnabled
		toggleBtn.Text = espEnabled and "ESP: ON" or "ESP: OFF"
		toggleBtn.BackgroundColor3 = espEnabled and Color3.fromRGB(28, 130, 72) or Color3.fromRGB(145, 42, 42)
		setVisualsVisible(espEnabled)
		if not espEnabled then
			alertLabel.Visible = false
			alertUntil = 0
		end
	end)
end

targetBtn.MouseButton1Click:Connect(function()
	local cam = Workspace.CurrentCamera
	if not cam then return end
	Camera = cam

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	if localPlayer.Character then
		params.FilterDescendantsInstances = { localPlayer.Character, visualFolder }
	end
	local result = Workspace:Raycast(cam.CFrame.Position, cam.CFrame.LookVector * 12000, params)
	if result then
		targetPos = result.Position
		updateTargetMarker(targetPos)
		targetBtn.Text = "TARGET OK"
		targetBtn.BackgroundColor3 = Color3.fromRGB(35, 115, 70)
	else
		targetBtn.Text = "NO HIT"
		task.delay(1, function()
			targetBtn.Text = "SET TARGET"
			targetBtn.BackgroundColor3 = Color3.fromRGB(45, 55, 85)
		end)
	end
end)

-- ===== Поиск и ESP =====
local function normalizeName(name)
	local s = string.lower(tostring(name))
	s = string.gsub(s, "%s*%b()", "")
	s = string.gsub(s, "%s*%b{}", "")
	return string.gsub(s, "[^%w]", "")
end

local function matchKey(name)
	local norm = normalizeName(name)
	if norm == "" then return nil end
	for _, key in ipairs(TARGET_KEYS) do
		if string.find(norm, key, 1, true) then
			return key
		end
	end
	return nil
end

local function getShortLabel(name, key)
	if DISPLAY_NAMES[key] then return DISPLAY_NAMES[key] end
	local s = string.gsub(tostring(name), "%s*%b()", "")
	s = string.gsub(s, "%s*%b{}", "")
	return string.match(s, "^%s*(.-)%s*$") or name
end

local function isInsideTrackedModel(inst)
	local parent = inst.Parent
	while parent and parent ~= SEARCH_ROOT do
		if tracked[parent] then return true end
		parent = parent.Parent
	end
	return false
end

local function getAnchorPart(inst)
	if inst:IsA("BasePart") then return inst end
	if inst:IsA("Model") then
		if inst.PrimaryPart then return inst.PrimaryPart end
		for _, d in ipairs(inst:GetDescendants()) do
			if d:IsA("BasePart") then
				local ln = string.lower(d.Name)
				if d.Name == "Hinge" or string.find(ln, "body", 1, true) or string.find(ln, "engine", 1, true) or string.find(ln, "mount", 1, true) then
					return d
				end
			end
		end
		return inst:FindFirstChildWhichIsA("BasePart", true)
	end
	return nil
end

local function classifyMunition(key)
	if key and ROCKET_KEYS[key] then
		return "ROCKET"
	end
	return "BOMB"
end

local function removeTracked(inst, markAsDud)
	local data = tracked[inst]
	if data then
		pcall(function() data.box:Destroy() end)
		pcall(function() data.gui:Destroy() end)
		tracked[inst] = nil
	end
	pending[inst] = nil
	if markAsDud then
		ignoredDuds[inst] = true
	end
end

local function recordDrop(inst, key, part)
	local char = localPlayer.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if not root or not part then return end
	if (part.Position - root.Position).Magnitude <= 320 then
		local vel = part.AssemblyLinearVelocity
		local spd = vel and vel.Magnitude or 0
		lastDropInfo.key = key
		lastDropInfo.kind = classifyMunition(key)
		lastDropInfo.speedSts = spd
		lastDropInfo.time = os.clock()
	end
end

local function attachVisuals(inst, key)
	if tracked[inst] or ignoredDuds[inst] or not inst.Parent then return end
	local part = getAnchorPart(inst)
	if not part then
		if not pending[inst] then
			pending[inst] = key
			inst.DescendantAdded:Connect(function(d)
				if pending[inst] and not ignoredDuds[inst] and d:IsA("BasePart") then
					local k = pending[inst]
					pending[inst] = nil
					task.defer(function() attachVisuals(inst, k) end)
				end
			end)
		end
		return
	end

	local color = COLORS[key] or Color3.fromRGB(255, 70, 70)
	local shortName = getShortLabel(inst.Name, key)

	local box = Instance.new("SelectionBox")
	box.Name = "MunitionFrame"
	box.Adornee = inst:IsA("Model") and inst or part
	box.Color3 = color
	box.LineThickness = 0.05
	box.SurfaceTransparency = 1
	box.Visible = espEnabled
	box.Parent = visualFolder

	local gui = Instance.new("BillboardGui")
	gui.Name = "MunitionInfo"
	gui.Adornee = part
	gui.Size = UDim2.fromOffset(215, 54)
	gui.StudsOffset = Vector3.new(0, 4, 0)
	gui.AlwaysOnTop = true
	gui.Enabled = espEnabled
	gui.Parent = visualFolder

	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundColor3 = Color3.fromRGB(16, 18, 24)
	label.BackgroundTransparency = 0.25
	label.TextColor3 = color
	label.Font = Enum.Font.Code
	label.TextSize = 12
	label.TextWrapped = true
	label.Text = shortName
	label.Parent = gui

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = label

	local now = os.clock()
	local startPos = inst:IsA("Model") and inst:GetPivot().Position or part.Position
	tracked[inst] = {
		box = box,
		gui = gui,
		label = label,
		shortName = shortName,
		key = key,
		lastPos = startPos,
		lastTime = now,
		smoothSpeed = 0,
		stuckAnchorY = startPos.Y,
		stuckSince = now,
	}

	recordDrop(inst, key, part)
end

local function tryTrack(obj)
	if not (obj:IsA("Model") or obj:IsA("BasePart")) then return end
	if tracked[obj] or ignoredDuds[obj] or isInsideTrackedModel(obj) then return end
	local key = matchKey(obj.Name)
	if key then attachVisuals(obj, key) end
end

for _, obj in ipairs(SEARCH_ROOT:GetDescendants()) do tryTrack(obj) end
SEARCH_ROOT.DescendantAdded:Connect(function(obj)
	task.defer(function() if obj and obj.Parent then tryTrack(obj) end end)
end)

-- ===== Баллистика CCRP =====
local function computeBallistics(refPos, horizSpeed, goalPos, now)
	local dy = refPos.Y - goalPos.Y
	local horizDist = Vector3.new(goalPos.X - refPos.X, 0, goalPos.Z - refPos.Z).Magnitude

	local activeKey = lastDropInfo.key
	local isBallisticM = (activeKey == "ballisticrocketm")
	local activeKind = isBallisticM and "BALLISTIC_M" or classifyMunition(activeKey)
	local tag = DISPLAY_NAMES[activeKey] or activeKind

	if dy <= 10 or horizSpeed < 15 or horizDist < 1 then
		return false, 0, tag, false
	end

	local planeKmh = horizSpeed * STUDS_TO_METERS * 3.6
	local effectiveKmh = planeKmh

	if (now - lastDropInfo.time) <= 5 and lastDropInfo.speedSts > 10 then
		local dropKmh = lastDropInfo.speedSts * STUDS_TO_METERS * 3.6
		effectiveKmh = math.max(planeKmh, dropKmh)
	end

	if activeKind == "ROCKET" then
		effectiveKmh = math.clamp(effectiveKmh, ROCKET_MIN_KMH, ROCKET_MAX_KMH)
	elseif activeKind == "BOMB" then
		effectiveKmh = math.clamp(effectiveKmh, BOMB_MIN_KMH, BOMB_MAX_KMH)
	end

	local effectiveSpeedSts = (effectiveKmh / 3.6) / math.max(STUDS_TO_METERS, 1e-4)
	local g = math.max(Workspace.Gravity, 1)
	local fallTime = math.sqrt((2 * dy) / g)

	local kindFactor = (activeKind == "ROCKET") and 1.35 or (isBallisticM and 1.55 or 0.95)
	local altFactor = 1 + math.clamp(dy / 2500, 0, 0.35)
	local leadDist = effectiveSpeedSts * fallTime * kindFactor * altFactor
	local tolerance = math.clamp(dy * 0.14, 50, 210)

	local remainingStuds = horizDist - leadDist
	local remainingMeters = remainingStuds * STUDS_TO_METERS
	local shouldAlert = math.abs(remainingStuds) <= tolerance

	return true, remainingMeters, tag, shouldAlert
end

-- ===== Цикл обновления ESP и авто-баллистики =====
local lastPlanePos, lastPlaneTime = nil, os.clock()
local smoothVel = Vector3.zero

RunService.RenderStepped:Connect(function()
	local now = os.clock()
	Camera = Workspace.CurrentCamera or Camera

	if not espEnabled then
		alertLabel.Visible = false
		return
	end

	local char = localPlayer.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")

	for inst, data in pairs(tracked) do
		if not inst.Parent then
			removeTracked(inst, false)
		else
			local part = getAnchorPart(inst)
			if part then
				if data.gui.Adornee ~= part then data.gui.Adornee = part end
				local pos = inst:IsA("Model") and inst:GetPivot().Position or part.Position
				local dt = math.max(now - data.lastTime, 1e-4)
				local rawSpeed = (pos - data.lastPos).Magnitude / dt
				data.smoothSpeed = data.smoothSpeed + (rawSpeed - data.smoothSpeed) * math.clamp(dt * 12, 0, 1)
				data.lastPos, data.lastTime = pos, now

				-- Удаление упавших, но не взорвавшихся боеприпасов (на одной высоте >= 30 сек)
				if math.abs(pos.Y - data.stuckAnchorY) <= DUD_HEIGHT_TOLERANCE then
					if (now - data.stuckSince) >= DUD_TIMEOUT then
						removeTracked(inst, true)
						continue
					end
				else
					data.stuckAnchorY = pos.Y
					data.stuckSince = now
				end

				local distText = root and string.format("%.0f st", (pos - root.Position).Magnitude) or "?"
				local kmh = data.smoothSpeed * STUDS_TO_METERS * 3.6
				local speedText = SHOW_STUDS_IN_PARENTHESES
					and string.format("%.0f km/h (%.0f st/s)", kmh, data.smoothSpeed)
					or string.format("%.0f km/h", kmh)

				data.label.Text = string.format("%s\nD: %s | V: %s", data.shortName, distText, speedText)
			end
		end
	end

	if not targetPos then
		alertLabel.Visible = false
		return
	end

	ensureTargetMarker()
	targetMarker.Position = targetPos
	targetMarker.Transparency = 0.35
	targetBillboard.Enabled = true

	local refPos = root and root.Position or (Camera and Camera.CFrame.Position)
	local refSource = root and "HRP" or "CAM"
	if not refPos then
		alertLabel.Visible = false
		return
	end

	if lastPlanePos then
		local dt = math.max(now - lastPlaneTime, 1e-4)
		local rawVel = (refPos - lastPlanePos) / dt
		smoothVel = smoothVel:Lerp(rawVel, math.clamp(dt * 10, 0, 1))
	end
	lastPlanePos, lastPlaneTime = refPos, now

	local horizVel = Vector3.new(smoothVel.X, 0, smoothVel.Z)
	local horizSpeed = horizVel.Magnitude
	local toTarget = Vector3.new(targetPos.X - refPos.X, 0, targetPos.Z - refPos.Z)
	local aligned = (horizSpeed >= 15 and toTarget.Magnitude >= 1) and (horizVel.Unit:Dot(toTarget.Unit) >= 0.85)

	local valid, remainingMeters, tag, shouldAlert = computeBallistics(refPos, horizSpeed, targetPos, now)

	if valid and aligned and shouldAlert then
		alertTag = tag
		alertUntil = now + ALERT_HOLD_TIME
	end

	local showAlert = (now < alertUntil)
	alertLabel.Visible = showAlert
	if showAlert then
		alertLabel.Text = string.format("!сбрось бомбу! [%s]", alertTag)
	end

	if targetLabel then
		local remainText = valid and string.format("%.0f м", remainingMeters) or "-- м"
		if valid and not aligned then
			remainText = remainText .. " (вне курса)"
		end
		targetLabel.Text = string.format("КРН: %s (%s)\nДо сброса: %s", tag, refSource, remainText)
	end
end)
