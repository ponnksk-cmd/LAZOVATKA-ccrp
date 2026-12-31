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

-- ===== UI (Arceus X Neo) =====
local uiGui = Instance.new("ScreenGui")
uiGui.Name = "NeoEspToggleGui"
uiGui.ResetOnSpawn = false
uiGui.Parent = parentGui

local function makeBtn(name, text, yPos, color)
	local btn = Instance.new("TextButton")
	btn.Name = name
	btn.Size = UDim2.fromOffset(124, 32)
	btn.Position = UDim2.fromOffset(16, yPos)
	btn.BackgroundColor3 = color
	btn.TextColor3 = Color3.fromRGB(255, 255, 255)
	btn.Font = Enum.Font.GothamBold
	btn.TextSize = 11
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
local targetBtn = makeBtn("SetTargetButton", "SET TARGET", 178, Color3.fromRGB(45, 55, 85))

local profiles = { "AUTO", "FAB", "ROCKET" }
local profileIndex = 1
local profileBtn = makeBtn("ProfileButton", "MODE: AUTO", 216, Color3.fromRGB(65, 48, 95))

local alertLabel = Instance.new("TextLabel")
alertLabel.Name = "DropAlertLabel"
alertLabel.Size = UDim2.new(0, 420, 0, 62)
alertLabel.Position = UDim2.new(0.5, -210, 0.08, 0)
alertLabel.BackgroundColor3 = Color3.fromRGB(200, 30, 30)
alertLabel.BackgroundTransparency = 0.2
alertLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
alertLabel.Font = Enum.Font.GothamBlack
alertLabel.TextSize = 32
alertLabel.Text = "!сбрось бомбу!"
alertLabel.Visible = false
alertLabel.Parent = uiGui

local alertCorner = Instance.new("UICorner")
alertCorner.CornerRadius = UDim.new(0, 12)
alertCorner.Parent = alertLabel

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
				end
			end
		end
	end

	toggleBtn.MouseButton1Click:Connect(function()
		if moved then return end
		espEnabled = not espEnabled
		toggleBtn.Text = espEnabled and "ESP: ON" or "ESP: OFF"
		toggleBtn.BackgroundColor3 = espEnabled and Color3.fromRGB(28, 130, 72) or Color3.fromRGB(145, 42, 42)
		setVisualsVisible(espEnabled)
		if not espEnabled then alertLabel.Visible = false end
	end)
end

profileBtn.MouseButton1Click:Connect(function()
	profileIndex = (profileIndex % #profiles) + 1
	profileBtn.Text = "MODE: " .. profiles[profileIndex]
end)

-- ===== CCRP: авто-расчёт по скорости и высоте =====
local targetPos = nil
local targetMarker = nil

local function updateTargetMarker(pos)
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
	targetMarker.Position = pos
end

targetBtn.MouseButton1Click:Connect(function()
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	if localPlayer.Character then
		params.FilterDescendantsInstances = { localPlayer.Character, visualFolder }
	end
	local result = Workspace:Raycast(Camera.CFrame.Position, Camera.CFrame.LookVector * 12000, params)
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

local function attachVisuals(inst, key)
	if tracked[inst] or not inst.Parent then return end
	local part = getAnchorPart(inst)
	if not part then
		if not pending[inst] then
			pending[inst] = key
			inst.DescendantAdded:Connect(function(d)
				if pending[inst] and d:IsA("BasePart") then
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

	local startPos = inst:IsA("Model") and inst:GetPivot().Position or part.Position
	tracked[inst] = {
		box = box, gui = gui, label = label, shortName = shortName,
		lastPos = startPos, lastTime = os.clock(), smoothSpeed = 0,
	}
end

local function tryTrack(obj)
	if not (obj:IsA("Model") or obj:IsA("BasePart")) then return end
	if tracked[obj] or isInsideTrackedModel(obj) then return end
	local key = matchKey(obj.Name)
	if key then attachVisuals(obj, key) end
end

for _, obj in ipairs(SEARCH_ROOT:GetDescendants()) do tryTrack(obj) end
SEARCH_ROOT.DescendantAdded:Connect(function(obj)
	task.defer(function() if obj and obj.Parent then tryTrack(obj) end end)
end)

local lastPlanePos, lastPlaneTime = nil, os.clock()
local smoothVel = Vector3.zero

RunService.RenderStepped:Connect(function()
	if not espEnabled then
		alertLabel.Visible = false
		return
	end

	local char = localPlayer.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	local now = os.clock()

	-- Обновление ESP
	for inst, data in pairs(tracked) do
		if not inst.Parent then
			pcall(function() data.box:Destroy() end)
			pcall(function() data.gui:Destroy() end)
			tracked[inst] = nil
		else
			local part = getAnchorPart(inst)
			if part then
				if data.gui.Adornee ~= part then data.gui.Adornee = part end
				local pos = inst:IsA("Model") and inst:GetPivot().Position or part.Position
				local dt = math.max(now - data.lastTime, 1e-4)
				local rawSpeed = (pos - data.lastPos).Magnitude / dt
				data.smoothSpeed = data.smoothSpeed + (rawSpeed - data.smoothSpeed) * math.clamp(dt * 12, 0, 1)
				data.lastPos, data.lastTime = pos, now

				local distText = root and string.format("%.0f st", (pos - root.Position).Magnitude) or "?"
				local kmh = data.smoothSpeed * STUDS_TO_METERS * 3.6
				local speedText = SHOW_STUDS_IN_PARENTHESES
					and string.format("%.0f km/h (%.0f st/s)", kmh, data.smoothSpeed)
					or string.format("%.0f km/h", kmh)

				data.label.Text = string.format("%s\nD: %s | V: %s", data.shortName, distText, speedText)
			end
		end
	end

	-- Авто-баллистика по скорости и высоте самолёта
	if not root or not targetPos then
		alertLabel.Visible = false
		return
	end

	local planePos = root.Position
	if lastPlanePos then
		local dt = math.max(now - lastPlaneTime, 1e-4)
		local rawVel = (planePos - lastPlanePos) / dt
		smoothVel = smoothVel:Lerp(rawVel, math.clamp(dt * 10, 0, 1))
	end
	lastPlanePos, lastPlaneTime = planePos, now

	local dy = planePos.Y - targetPos.Y
	local horizVel = Vector3.new(smoothVel.X, 0, smoothVel.Z)
	local horizSpeed = horizVel.Magnitude
	local toTarget = Vector3.new(targetPos.X - planePos.X, 0, targetPos.Z - planePos.Z)
	local horizDist = toTarget.Magnitude

	if dy <= 10 or horizSpeed < 15 or horizDist < 1 then
		alertLabel.Visible = false
		return
	end

	if horizVel.Unit:Dot(toTarget.Unit) < 0.85 then
		alertLabel.Visible = false
		return
	end

	local g = math.max(Workspace.Gravity, 1)
	local mode = profiles[profileIndex]
	local fallTime = math.sqrt((2 * dy) / g)

	-- Поправка по режиму (без ручных таблиц под каждую цель)
	local timeScale = (mode == "ROCKET") and 1.35 or (mode == "FAB" and 0.92 or 1.0)
	local leadDist = horizSpeed * fallTime * timeScale
	local tolerance = math.clamp(dy * 0.14, 45, 180)

	alertLabel.Visible = (math.abs(horizDist - leadDist) <= tolerance)
end)
