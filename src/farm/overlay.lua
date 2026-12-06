-- Autofarm overlay: what the farm is doing and where it goes next.
--   step card : a small plate (top right) with every planned step, the current one lit, done ones ticked, skipped ones struck,
--               the live status line under the current step and the run timer.
--   route     : the next move drawn in the world (engine Beams between Attachments in Terrain): the car's lift / hop / drop as one
--               broken line, a tracer from you to where you walk next, and a light pillar on the target. Nothing is drawn per frame in Lua.
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local lp = Players.LocalPlayer

local O = { Card = true, Route = true, Color = Color3.fromRGB(194, 200, 210), Next = Color3.fromRGB(76, 217, 139) }

local WHITE = Color3.new(1, 1, 1)
local BG = Color3.fromRGB(15, 18, 25)
local DIM = Color3.fromRGB(110, 116, 128)
local DONE = Color3.fromRGB(76, 217, 139)
local FAIL = Color3.fromRGB(255, 90, 106)

local gui, card, list, statusL, timerL, titleL
local banner, bannerHead, bannerSub, bannerTime, bannerDot, bannerConn, bannerShown
local rows = {}
local steps, cur, t0 = {}, 0, nil
local folder, att = nil, {}
local beams = {}
local tracerA, tracerB, tracer, pillarA, pillarB, pillar
local timerConn

local function guiParent()
	local ok, h = pcall(function() return gethui and gethui() end)
	if ok and h then return h end
	-- never CoreGui: the game reports GUIs it finds there
	return lp:WaitForChild("PlayerGui")
end
local function new(class, props, parent)
	local i = Instance.new(class)
	for k, v in pairs(props) do i[k] = v end
	if parent then i.Parent = parent end
	return i
end
local function corner(inst, r) new("UICorner", { CornerRadius = UDim.new(0, r) }, inst) end

local function build()
	if gui then return end
	gui = new("ScreenGui", { Name = tostring(math.random(1e6, 9e6)), ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 4, ZIndexBehavior = Enum.ZIndexBehavior.Sibling }, guiParent())
	card = new("CanvasGroup", { GroupTransparency = 1, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -18, 0, 70), Size = UDim2.fromOffset(250, 0), AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = BG, BackgroundTransparency = .14, BorderSizePixel = 0, Visible = false }, gui)
	corner(card, 10)
	new("UIStroke", { Color = WHITE, Transparency = .9, Thickness = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, card)
	new("UIPadding", { PaddingTop = UDim.new(0, 12), PaddingBottom = UDim.new(0, 12), PaddingLeft = UDim.new(0, 14), PaddingRight = UDim.new(0, 14) }, card)
	new("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, card)
	local head = new("Frame", { Size = UDim2.new(1, 0, 0, 16), BackgroundTransparency = 1, LayoutOrder = 0 }, card)
	titleL = new("TextLabel", { Size = UDim2.new(1, -60, 1, 0), BackgroundTransparency = 1, Text = "AUTOFARM", TextColor3 = DIM, TextSize = 11,
		Font = Enum.Font.BuilderSansBold, TextXAlignment = Enum.TextXAlignment.Left }, head)
	timerL = new("TextLabel", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(1, 0), Size = UDim2.new(0, 60, 1, 0), BackgroundTransparency = 1, Text = "0:00",
		TextColor3 = DIM, TextSize = 11, Font = Enum.Font.BuilderSansMedium, TextXAlignment = Enum.TextXAlignment.Right }, head)
	list = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, LayoutOrder = 1 }, card)
	new("UIListLayout", { Padding = UDim.new(0, 3), SortOrder = Enum.SortOrder.LayoutOrder }, list)
	statusL = new("TextLabel", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, Text = "", TextColor3 = O.Color,
		TextSize = 12, Font = Enum.Font.BuilderSans, TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Left, LayoutOrder = 2 }, card)
	banner = new("CanvasGroup", { AnchorPoint = Vector2.new(.5, 0), Position = UDim2.new(.5, 0, 0, -40), Size = UDim2.fromOffset(330, 66), GroupTransparency = 1,
		BackgroundColor3 = BG, BackgroundTransparency = .08, BorderSizePixel = 0, Visible = false }, gui)
	corner(banner, 14)
	new("UIStroke", { Color = Color3.fromRGB(255, 90, 106), Transparency = .55, Thickness = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, banner)
	bannerDot = new("Frame", { AnchorPoint = Vector2.new(0, .5), Position = UDim2.new(0, 18, .5, 0), Size = UDim2.fromOffset(12, 12), BackgroundColor3 = FAIL, BorderSizePixel = 0 }, banner)
	corner(bannerDot, 6)
	bannerHead = new("TextLabel", { Position = UDim2.fromOffset(42, 11), Size = UDim2.new(1, -120, 0, 18), BackgroundTransparency = 1, Text = "WANTED", TextColor3 = WHITE,
		TextSize = 14, Font = Enum.Font.BuilderSansBold, TextXAlignment = Enum.TextXAlignment.Left }, banner)
	bannerSub = new("TextLabel", { Position = UDim2.fromOffset(42, 32), Size = UDim2.new(1, -120, 0, 22), BackgroundTransparency = 1, Text = "waiting for it to clear", TextColor3 = O.Color,
		TextSize = 12, Font = Enum.Font.BuilderSans, TextXAlignment = Enum.TextXAlignment.Left }, banner)
	bannerTime = new("TextLabel", { AnchorPoint = Vector2.new(1, .5), Position = UDim2.new(1, -16, .5, 0), Size = UDim2.fromOffset(70, 30), BackgroundTransparency = 1, Text = "",
		TextColor3 = WHITE, TextSize = 22, Font = Enum.Font.BuilderSansBold, TextXAlignment = Enum.TextXAlignment.Right }, banner)
	folder = new("Folder", { Name = tostring(math.random(1e6, 9e6)) }, workspace.Terrain)
end

local TI_IN = TweenInfo.new(0.45, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
local TI_OUT = TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
local function showCard(on)
	if not card then return end
	if on then
		card.Visible = true
		card.Position = UDim2.new(1, 20, 0, 70)
		TweenService:Create(card, TI_IN, { GroupTransparency = 0, Position = UDim2.new(1, -18, 0, 70) }):Play()
	else
		local tw = TweenService:Create(card, TI_OUT, { GroupTransparency = 1, Position = UDim2.new(1, 20, 0, 70) })
		tw.Completed:Connect(function() if card and card.GroupTransparency >= 0.99 then card.Visible = false end end)
		tw:Play()
	end
end

-- the "wanted: waiting for it to clear" banner (top centre). level = the wanted level, clearAt = unix time the game clears it (or nil:
-- then the time spent waiting is counted up instead). Slides in, the dot pulses, slides out when it is over.
function O.Wanted(on, level, clearAt)
	if on then
		build()
		if not bannerShown then
			bannerShown = true
			local since = os.clock()
			banner.Visible = true
			banner.Position = UDim2.new(.5, 0, 0, -40)
			TweenService:Create(banner, TI_IN, { GroupTransparency = 0, Position = UDim2.new(.5, 0, 0, 26) }):Play()
			if bannerConn then bannerConn:Disconnect() end
			bannerConn = RunService.Heartbeat:Connect(function()
				if not banner then return end
				bannerDot.BackgroundTransparency = 0.5 - 0.5 * math.sin(os.clock() * 4)
				local left = O.WantedClear and (O.WantedClear - os.time()) or nil
				if left then
					bannerTime.Text = ("%d:%02d"):format(math.max(left, 0) // 60, math.max(left, 0) % 60)
					bannerSub.Text = "hiding, it clears by itself"
				else
					local e = math.floor(os.clock() - since)
					bannerTime.Text = ("%d:%02d"):format(e // 60, e % 60)
					bannerSub.Text = "hiding, waiting for it to clear"
				end
			end)
		end
		O.WantedClear = clearAt
		if bannerHead then bannerHead.Text = level and ("WANTED  " .. ("%.1f"):format(level)) or "WANTED" end
	elseif bannerShown then
		bannerShown = false
		if bannerConn then bannerConn:Disconnect(); bannerConn = nil end
		if banner then
			local tw = TweenService:Create(banner, TI_OUT, { GroupTransparency = 1, Position = UDim2.new(.5, 0, 0, -40) })
			tw.Completed:Connect(function() if banner and not bannerShown then banner.Visible = false end end)
			tw:Play()
		end
	end
end

local function paintRows()
	for i, r in ipairs(rows) do
		local st = steps[i] and steps[i].state or "todo"
		local active = i == cur and st == "todo"
		r.dot.BackgroundColor3 = st == "done" and DONE or (st == "fail" and FAIL or (active and O.Next or DIM))
		r.dot.BackgroundTransparency = (active or st ~= "todo") and 0 or .5
		r.label.TextColor3 = active and WHITE or ((st == "done" or st == "skip") and DIM or O.Color)
		r.label.Text = (st == "skip" and "<s>" .. steps[i].name .. "</s>") or steps[i].name
		r.label.Font = active and Enum.Font.BuilderSansBold or Enum.Font.BuilderSans
		r.mark.Text = st == "done" and "✓" or (st == "fail" and "✕" or (active and "•••" or ""))
		r.mark.TextColor3 = st == "fail" and FAIL or (active and O.Next or DONE)
	end
end

-- list = { "Jeweler · power box", ... }
function O.SetSteps(names)
	build()
	for _, r in ipairs(rows) do r.frame:Destroy() end
	rows, steps, cur = {}, {}, 1
	for i, n in ipairs(names) do
		steps[i] = { name = n, state = "todo" }
		local f = new("Frame", { Size = UDim2.new(1, 0, 0, 18), BackgroundTransparency = 1, LayoutOrder = i }, list)
		local dot = new("Frame", { AnchorPoint = Vector2.new(0, .5), Position = UDim2.new(0, 0, .5, 0), Size = UDim2.fromOffset(6, 6), BorderSizePixel = 0 }, f)
		corner(dot, 3)
		local label = new("TextLabel", { Position = UDim2.fromOffset(14, 0), Size = UDim2.new(1, -44, 1, 0), BackgroundTransparency = 1, RichText = true, TextSize = 13,
			TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd, Text = n }, f)
		local mark = new("TextLabel", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(1, 0), Size = UDim2.new(0, 30, 1, 0), BackgroundTransparency = 1,
			TextSize = 12, Font = Enum.Font.BuilderSansBold, TextXAlignment = Enum.TextXAlignment.Right, Text = "" }, f)
		rows[i] = { frame = f, dot = dot, label = label, mark = mark }
	end
	paintRows()
end

function O.Begin()
	build()
	t0 = os.clock()
	if O.Card then showCard(true) end
	if timerConn then timerConn:Disconnect() end
	local last = -1
	timerConn = RunService.Heartbeat:Connect(function()
		local s = math.floor(os.clock() - (t0 or os.clock()))
		if s ~= last then last = s; timerL.Text = ("%d:%02d"):format(s // 60, s % 60) end
	end)
end

function O.Step(i) cur = i; paintRows() end
function O.Mark(i, state) if steps[i] then steps[i].state = state; paintRows() end end
function O.Status(s) if statusL then statusL.Text = s or "" end end
function O.SetVisible(v) O.Card = v; if card then if v and t0 ~= nil then showCard(true) else showCard(false) end end end

-- world drawing ----------------------------------------------------------------------------------------------------------------
local function point(i, pos)
	local a = att[i]
	if not a then a = new("Attachment", {}, workspace.Terrain); att[i] = a end
	a.WorldPosition = pos
	return a
end
local function beam(i, a0, a1, width, color, alpha)
	local b = beams[i]
	if not b then
		b = new("Beam", { FaceCamera = true, Segments = 1, LightEmission = .6, LightInfluence = 0, Texture = "", TextureSpeed = 0 }, folder)
		beams[i] = b
	end
	b.Attachment0, b.Attachment1 = a0, a1
	b.Width0, b.Width1 = width, width
	b.Color = ColorSequence.new(color)
	b.Transparency = NumberSequence.new(alpha)
	b.Enabled = true
	return b
end

-- the planned path: a list of world points (car lift / hops / drop, or a walk), plus the final target for the pillar
function O.Path(points, target)
	if not O.Route then O.Clear(); return end
	build()
	for i = #points, #beams do if beams[i] then beams[i].Enabled = false end end
	local prev
	for i, p in ipairs(points) do
		local a = point(i, p)
		if prev then beam(i - 1, prev, a, 0.6, O.Color, .25) end
		prev = a
	end
	if target then
		pillarA = pillarA or new("Attachment", {}, workspace.Terrain)
		pillarB = pillarB or new("Attachment", {}, workspace.Terrain)
		pillarA.WorldPosition, pillarB.WorldPosition = target, target + Vector3.new(0, 120, 0)
		pillar = pillar or new("Beam", { FaceCamera = true, Segments = 1, LightEmission = 1, LightInfluence = 0, Texture = "" }, folder)
		pillar.Attachment0, pillar.Attachment1 = pillarA, pillarB
		pillar.Width0, pillar.Width1 = 2.2, 0.4
		pillar.Color = ColorSequence.new(O.Next)
		pillar.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, .15), NumberSequenceKeypoint.new(1, 1) })
		pillar.Enabled = true
	elseif pillar then
		pillar.Enabled = false
	end
end

-- tracer from you to the next spot on foot (follows your character by itself: Attachment0 lives in your root part)
function O.Tracer(pos)
	if not O.Route or not pos then if tracer then tracer.Enabled = false end; return end
	build()
	local hrp = lp.Character and lp.Character:FindFirstChild("HumanoidRootPart")
	if not hrp then return end
	if not tracerA or tracerA.Parent ~= hrp then
		if tracerA then tracerA:Destroy() end
		tracerA = new("Attachment", { Name = tostring(math.random(1e6, 9e6)) }, hrp)
	end
	tracerB = tracerB or new("Attachment", {}, workspace.Terrain)
	tracerB.WorldPosition = pos
	tracer = tracer or new("Beam", { FaceCamera = true, Segments = 1, LightEmission = .8, LightInfluence = 0, Texture = "" }, folder)
	tracer.Attachment0, tracer.Attachment1 = tracerA, tracerB
	tracer.Width0, tracer.Width1 = 0.25, 0.25
	tracer.Color = ColorSequence.new(O.Next)
	tracer.Transparency = NumberSequence.new(.2)
	tracer.Enabled = true
end

function O.Clear()
	for _, b in ipairs(beams) do b.Enabled = false end
	if tracer then tracer.Enabled = false end
	if pillar then pillar.Enabled = false end
end

function O.End()
	O.Clear()
	t0 = nil
	if timerConn then timerConn:Disconnect(); timerConn = nil end
	O.Wanted(false)
	showCard(false)
end

function O.Destroy()
	O.End()
	for _, a in pairs(att) do pcall(function() a:Destroy() end) end
	for _, a in ipairs({ tracerA, tracerB, pillarA, pillarB }) do pcall(function() a:Destroy() end) end
	if folder then pcall(function() folder:Destroy() end) end
	if gui then pcall(function() gui:Destroy() end) end
	if bannerConn then bannerConn:Disconnect(); bannerConn = nil end
	banner, bannerShown = nil, false
	gui, card, folder, tracer, pillar, tracerA, tracerB, pillarA, pillarB = nil, nil, nil, nil, nil, nil, nil, nil, nil
	att, beams, rows = {}, {}, {}
end

return O
