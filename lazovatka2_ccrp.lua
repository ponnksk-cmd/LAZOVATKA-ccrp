-- Единый Tracker + CCRP (!сбрось бомбу!) для Lazovatka 2 (Arceus X Neo)
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")
local CoreGui = game:GetService("CoreGui")
local UserInputService = game:GetService("UserInputService")

local localPlayer = Players.LocalPlayer
local SEARCH_ROOT = Workspace
local Camera = Workspace.CurrentCamera

local STUDS_TO_METERS = 0.28
local SHOW_STUDS_IN_PARENTHESES = false

-- Настраиваемые параметры (меняются и через меню)
local alertHoldTime = 3.0
local dudTimeout = 30.0
local dudHeightTolerance = 0.6
local climbRespawnStuds = 5.0
local showTargetMarker = true
local autoAltEnabled = true

-- Ориентиры высоты полёта по режимам (в метрах, используются при AUTO ALT: OFF)
local TARGET_ALTITUDES_M = {
	AUTO = 650,
	FAB = 450,
	ROCKET = 950,
}
local customTargetAltM = nil
local smoothAutoAltM = nil

local TARGET_KEYS = {
	"ballisticrocketm",
	"ballisticrocket",
	"x101",
	"s8000",
	"58000",
	"kab500kr",
	"kab500",
	"fab3000",
	"fab500",
	"umpk",
}

local COLORS = {
	ballisticrocketm = Color3.fromRGB(255, 60, 130),
	ballisticrocket = Color3.fromRGB(255, 60, 130),
	x101 = Color3.fromRGB(255, 70, 70),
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
	x101 = "X-101",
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
local duds = {} -- [inst] = { key = key, y = number }

local alertUntil = 0
local alertMode = "AUTO"
local alertMeters = 0

-- Стабилизация дистанции и курса
local smoothRemainingMeters = nil
local lastDisplayedMeters = nil
local smoothHorizVel = Vector3.zero
local hasSmoothVel = false

-- ===== UI (Arceus X Neo) =====
local uiGui = Instance.new("ScreenGui")
uiGui.Name = "NeoEspToggleGui"
uiGui.ResetOnSpawn = false
uiGui.Parent = parentGui

local function makeBtn(name, text, yPos, color, parent)
	local btn = Instance.new("TextButton")
	btn.Name = name
	btn.Size = UDim2.fromOffset(124, 32)
	btn.Position = UDim2.fromOffset(16, yPos)
	btn.BackgroundColor3 = color
	btn.TextColor3 = Color3.fromRGB(255, 255, 255)
	btn.Font = Enum.Font.GothamBold
	btn.TextSize = 11
	btn.Text = text
	btn.Parent = parent or uiGui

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

local function makeDraggable(frameOrBtn, handle, onClick)
	local dragging, dragStart, startPos, moved = false, nil, nil, false
	local target = handle or frameOrBtn

	target.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			moved = false
			dragStart = input.Position
			startPos = frameOrBtn.Position
		end
	end)

	target.InputChanged:Connect(function(input)
		if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType.Touch) then
			local delta = input.Position - dragStart
			if delta.Magnitude > 6 then moved = true end
			frameOrBtn.Position = UDim2.new(
				startPos.X.Scale, startPos.X.Offset + delta.X,
				startPos.Y.Scale, startPos.Y.Offset + delta.Y
			)
		end
	end)

	UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = false
		end
	end)

	if onClick and target:IsA("GuiButton") then
		target.MouseButton1Click:Connect(function()
			if not moved then onClick() end
		end)
	end
end

local toggleBtn = makeBtn("ToggleButton", "ESP: ON", 140, Color3.fromRGB(28, 130, 72))
local targetBtn = makeBtn("SetTargetButton", "SET TARGET", 178, Color3.fromRGB(45, 55, 85))

local profiles = { "AUTO", "FAB", "ROCKET" }
local profileIndex = 1
local profileBtn = makeBtn("ProfileButton", "MODE: AUTO", 216, Color3.fromRGB(65, 48, 95))
local menuBtn = makeBtn("MenuButton", "MENU", 254, Color3.fromRGB(38, 44, 62))

local alertLabel = Instance.new("TextLabel")
alertLabel.Name = "DropAlertLabel"
alertLabel.Size = UDim2.new(0, 460, 0, 62)
alertLabel.Position = UDim2.new(0.5, -230, 0.08, 0)
alertLabel.BackgroundColor3 = Color3.fromRGB(200, 30, 30)
alertLabel.BackgroundTransparency = 0.2
alertLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
alertLabel.Font = Enum.Font.GothamBlack
alertLabel.TextSize = 30
alertLabel.Text = "!сбрось бомбу!"
alertLabel.Visible = false
alertLabel.Parent = uiGui

local alertCorner = Instance.new("UICorner")
alertCorner.CornerRadius = UDim.new(0, 12)
alertCorner.Parent = alertLabel

-- ===== Меню настроек =====
local menuPanel = Instance.new("Frame")
menuPanel.Name = "SettingsMenu"
menuPanel.Size = UDim2.fromOffset(262, 368)
menuPanel.Position = UDim2.fromOffset(152, 140)
menuPanel.BackgroundColor3 = Color3.fromRGB(18, 21, 30)
menuPanel.BackgroundTransparency = 0.08
menuPanel.Visible = false
menuPanel.Parent = uiGui

local menuCorner = Instance.new("UICorner")
menuCorner.CornerRadius = UDim.new(0, 10)
menuCorner.Parent = menuPanel

local menuStroke = Instance.new("UIStroke")
menuStroke.Color = Color3.fromRGB(120, 140, 190)
menuStroke.Transparency = 0.5
menuStroke.Thickness = 1
menuStroke.Parent = menuPanel

local menuHeader = Instance.new("TextLabel")
menuHeader.Size = UDim2.new(1, -16, 0, 28)
menuHeader.Position = UDim2.fromOffset(8, 6)
menuHeader.BackgroundTransparency = 1
menuHeader.TextColor3 = Color3.fromRGB(235, 240, 255)
menuHeader.Font = Enum.Font.GothamBold
menuHeader.TextSize = 13
menuHeader.TextXAlignment = Enum.TextXAlignment.Left
menuHeader.Text = "CCRP & ESP MENU"
menuHeader.Parent = menuPanel

makeDraggable(menuPanel, menuHeader)

local function makeMenuBtn(text, order, color, callback)
	local btn = Instance.new("TextButton")
	btn.Size = UDim2.new(1, -16, 0, 30)
	btn.Position = UDim2.fromOffset(8, 38 + (order - 1) * 35)
	btn.BackgroundColor3 = color
	btn.TextColor3 = Color3.fromRGB(255, 255, 255)
	btn.Font = Enum.Font.GothamBold
	btn.TextSize = 11
	btn.Text = text
	btn.Parent = menuPanel

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 7)
	corner.Parent = btn

	btn.MouseButton1Click:Connect(function()
		callback(btn)
	end)
	return btn
end

-- ===== CCRP: цель и метка КРН =====
local targetPos = nil
local targetMarker = nil
local targetBillboard = nil
local targetLabel = nil

local function computeAutoAltitudeM(mode, horizSpeedStudsPerSec)
	local speedKmh = horizSpeedStudsPerSec * STUDS_TO_METERS * 3.6
	local g = math.max(Workspace.Gravity, 1)
	local gravFactor = 196.2 / g
	local modeFactor = (mode == "ROCKET") and 1.35 or (mode == "FAB" and 0.78 or 1.0)
	local rawAltM = (speedKmh * 1.15 + 180) * modeFactor * gravFactor
	return math.clamp(rawAltM, 250, 2400)
end

local function getRequiredAltitudeM(mode, horizSpeedStudsPerSec, dt)
	if autoAltEnabled then
		local targetAlt = computeAutoAltitudeM(mode, horizSpeedStudsPerSec)
		if smoothAutoAltM == nil then
			smoothAutoAltM = targetAlt
		else
			local alpha = math.clamp(dt * 2.5, 0.02, 0.25)
			smoothAutoAltM = smoothAutoAltM + (targetAlt - smoothAutoAltM) * alpha
		end
		return smoothAutoAltM
	end

	if customTargetAltM ~= nil then
		return customTargetAltM
	end
	return TARGET_ALTITUDES_M[mode] or 650
end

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
		targetBillboard.Size = UDim2.fromOffset(275, 82)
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
		targetLabel.Text = "КРН: AUTO\nДо сброса: -- м\nALT: -- м (AUTO)"
		targetLabel.Parent = targetBillboard

		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 6)
		corner.Parent = targetLabel
	end
end

local function syncTargetMarkerVisibility()
	local visible = espEnabled and showTargetMarker and (targetPos ~= nil)
	if targetMarker then
		targetMarker.Transparency = visible and 0.35 or 1
	end
	if targetBillboard then
		targetBillboard.Enabled = visible
	end
end

local function updateTargetMarker(pos)
	ensureTargetMarker()
	targetMarker.Position = pos
	syncTargetMarkerVisibility()
end

-- ===== ESP боеприпасов =====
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

local function removeTracked(inst, markAsDud, key, yPos)
	local data = tracked[inst]
	if data then
		pcall(function() data.box:Destroy() end)
		pcall(function() data.gui:Destroy() end)
		tracked[inst] = nil
	end
	pending[inst] = nil
	if markAsDud then
		duds[inst] = { key = key, y = yPos or 0 }
	end
end

local function attachVisuals(inst, key)
	if tracked[inst] or duds[inst] or not inst.Parent then return end
	local part = getAnchorPart(inst)
	if not part then
		if not pending[inst] then
			pending[inst] = key
			inst.DescendantAdded:Connect(function(d)
				if pending[inst] and not duds[inst] and d:IsA("BasePart") then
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
end

local function tryTrack(obj)
	if not (obj:IsA("Model") or obj:IsA("BasePart")) then return end
	if tracked[obj] or duds[obj] or isInsideTrackedModel(obj) then return end
	local key = matchKey(obj.Name)
	if key then attachVisuals(obj, key) end
end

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
	syncTargetMarkerVisibility()
end

local function toggleEsp()
	espEnabled = not espEnabled
	toggleBtn.Text = espEnabled and "ESP: ON" or "ESP: OFF"
	toggleBtn.BackgroundColor3 = espEnabled and Color3.fromRGB(28, 130, 72) or Color3.fromRGB(145, 42, 42)
	setVisualsVisible(espEnabled)
	if not espEnabled then
		alertLabel.Visible = false
		alertUntil = 0
		smoothRemainingMeters = nil
		lastDisplayedMeters = nil
	end
end

local function cycleMode()
	profileIndex = (profileIndex % #profiles) + 1
	profileBtn.Text = "MODE: " .. profiles[profileIndex]
	smoothRemainingMeters = nil
	smoothAutoAltM = nil
end

makeDraggable(toggleBtn, toggleBtn, toggleEsp)
profileBtn.MouseButton1Click:Connect(cycleMode)

menuBtn.MouseButton1Click:Connect(function()
	menuPanel.Visible = not menuPanel.Visible
	menuBtn.BackgroundColor3 = menuPanel.Visible and Color3.fromRGB(70, 110, 190) or Color3.fromRGB(38, 44, 62)
end)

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
		smoothRemainingMeters = nil
		lastDisplayedMeters = nil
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

local holdPresets = { 3.0, 5.0, 1.0 }
local holdIdx = 1
makeMenuBtn("CCRP HOLD: 3s", 1, Color3.fromRGB(52, 60, 82), function(btn)
	holdIdx = (holdIdx % #holdPresets) + 1
	alertHoldTime = holdPresets[holdIdx]
	btn.Text = string.format("CCRP HOLD: %.0fs", alertHoldTime)
end)

local dudPresets = { 30, 15, 60 }
local dudIdx = 1
makeMenuBtn("DUD TIME: 30s", 2, Color3.fromRGB(52, 60, 82), function(btn)
	dudIdx = (dudIdx % #dudPresets) + 1
	dudTimeout = dudPresets[dudIdx]
	btn.Text = string.format("DUD TIME: %ds", dudTimeout)
end)

local climbPresets = { 5, 15, 30 }
local climbIdx = 1
makeMenuBtn("CLIMB RETURN: 5st", 3, Color3.fromRGB(52, 60, 82), function(btn)
	climbIdx = (climbIdx % #climbPresets) + 1
	climbRespawnStuds = climbPresets[climbIdx]
	btn.Text = string.format("CLIMB RETURN: %dst", climbRespawnStuds)
end)

local altPresets = { nil, 350, 450, 650, 950, 1200 }
local altIdx = 1
local altPresetBtn = makeMenuBtn("TARGET ALT: AUTO", 4, Color3.fromRGB(48, 76, 108), function(btn)
	altIdx = (altIdx % #altPresets) + 1
	customTargetAltM = altPresets[altIdx]
	btn.Text = customTargetAltM and string.format("TARGET ALT: %d м", customTargetAltM) or "TARGET ALT: AUTO"
end)

makeMenuBtn("АВТО РАСЧЁТ ВЫСОТЫ: ON", 5, Color3.fromRGB(36, 118, 92), function(btn)
	autoAltEnabled = not autoAltEnabled
	smoothAutoAltM = nil
	btn.Text = autoAltEnabled and "АВТО РАСЧЁТ ВЫСОТЫ: ON" or "АВТО РАСЧЁТ ВЫСОТЫ: OFF"
	btn.BackgroundColor3 = autoAltEnabled and Color3.fromRGB(36, 118, 92) or Color3.fromRGB(108, 56, 56)
	altPresetBtn.BackgroundTransparency = autoAltEnabled and 0.45 or 0
end)
altPresetBtn.BackgroundTransparency = 0.45

makeMenuBtn("MARKER KRN: ON", 6, Color3.fromRGB(40, 95, 75), function(btn)
	showTargetMarker = not showTargetMarker
	btn.Text = showTargetMarker and "MARKER KRN: ON" or "MARKER KRN: OFF"
	btn.BackgroundColor3 = showTargetMarker and Color3.fromRGB(40, 95, 75) or Color3.fromRGB(110, 45, 45)
	syncTargetMarkerVisibility()
end)

makeMenuBtn("CLEAR TARGET", 7, Color3.fromRGB(120, 48, 48), function()
	targetPos = nil
	smoothRemainingMeters = nil
	lastDisplayedMeters = nil
	smoothAutoAltM = nil
	targetBtn.Text = "SET TARGET"
	targetBtn.BackgroundColor3 = Color3.fromRGB(45, 55, 85)
	syncTargetMarkerVisibility()
end)

makeMenuBtn("RESPAWN DUDS", 8, Color3.fromRGB(75, 58, 115), function()
	for inst, info in pairs(duds) do
		duds[inst] = nil
		if inst and inst.Parent then
			attachVisuals(inst, info.key or matchKey(inst.Name) or "fab500")
		end
	end
end)

for _, obj in ipairs(SEARCH_ROOT:GetDescendants()) do tryTrack(obj) end
SEARCH_ROOT.DescendantAdded:Connect(function(obj)
	task.defer(function() if obj and obj.Parent then tryTrack(obj) end end)
end)

local lastPlanePos, lastPlaneTime = nil, os.clock()
local lastDudCheck = 0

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

				if math.abs(pos.Y - data.stuckAnchorY) <= dudHeightTolerance then
					if (now - data.stuckSince) >= dudTimeout then
						removeTracked(inst, true, data.key, pos.Y)
						continue
					end
				else
					data.stuckAnchorY = pos.Y
					data.stuckSince = now
				end

				local distText = root and string.format("%.0f st", (pos - root.Position).Magnitude) or "?"
				local kmh = data.smoothSpeed * STUDS_TO_METERS
