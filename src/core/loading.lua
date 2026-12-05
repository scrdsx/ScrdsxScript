-- Loading screen (v8 "Carbon"): no black screen and no card. The game stays visible behind a dim; a bare lockup fades up in the middle:
-- logo + name, the version in small caps, a 2 px lime progress line, and what it is waiting for + the % in monospace. Driven by real
-- readiness checks (about 1.2 s when the game is ready), then it fades away.
local TweenService = game:GetService("TweenService")
local Players = game:GetService("Players")
local Logo = __import("core/logo")

local Loading = {}

local function tween(o, t, p, style, dir)
	local tw = TweenService:Create(o, TweenInfo.new(t, style or Enum.EasingStyle.Quint, dir or Enum.EasingDirection.Out), p)
	tw:Play()
	return tw
end

local function guiParent()
	local ok, h = pcall(function() return gethui and gethui() end)
	if ok and h then return h end
	ok, h = pcall(function() return game:GetService("CoreGui") end)
	if ok and h then return h end
	return Players.LocalPlayer:WaitForChild("PlayerGui")
end

-- wait for cond() up to timeout seconds; returns whether it became true
local function waitFor(cond, timeout)
	local t = os.clock()
	while not cond() do
		if os.clock() - t > timeout then return false end
		task.wait(.05)
	end
	return true
end

local C = {
	dim = Color3.fromRGB(6, 7, 9), text = Color3.fromRGB(236, 239, 244), sub = Color3.fromRGB(150, 156, 168),
	track = Color3.fromRGB(44, 48, 56), accent = Color3.fromRGB(198, 241, 106),
}
local function pickFont(n, fb) local ok, f = pcall(function() return Enum.Font[n] end); return (ok and f) or fb end
local TITLE_FONT = pickFont("MontserratBold", Enum.Font.GothamBold)
local MONO = pickFont("RobotoMono", Enum.Font.Code)

local function label(parent, props)
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1; l.TextXAlignment = Enum.TextXAlignment.Left
	for k, v in pairs(props) do l[k] = v end
	l.Parent = parent
	return l
end

function Loading.run(title, subtitle, extraSteps)
	local gui = Instance.new("ScreenGui")
	gui.Name = tostring(math.random(1e6, 9e6)); gui.ResetOnSpawn = false; gui.IgnoreGuiInset = true
	gui.DisplayOrder = 1000; gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.Parent = guiParent()

	local dim = Instance.new("Frame")
	dim.Size = UDim2.fromScale(1, 1); dim.BackgroundColor3 = C.dim; dim.BackgroundTransparency = 1; dim.BorderSizePixel = 0; dim.Parent = gui
	tween(dim, .35, { BackgroundTransparency = .3 })

	-- no card: a bare lockup in the middle of the screen (logo + name), a hairline progress bar, the step and the % in monospace
	local card = Instance.new("CanvasGroup")
	card.AnchorPoint = Vector2.new(.5, .5); card.Position = UDim2.new(.5, 0, .5, 12); card.Size = UDim2.fromOffset(300, 110)
	card.BackgroundTransparency = 1; card.BorderSizePixel = 0; card.GroupTransparency = 1; card.Parent = gui
	local cam = workspace.CurrentCamera
	local sc = Instance.new("UIScale"); sc.Scale = math.clamp((cam and cam.ViewportSize.Y or 800) / 840, .85, 1.35); sc.Parent = card
	tween(card, .45, { Position = UDim2.fromScale(.5, .5), GroupTransparency = 0 }, Enum.EasingStyle.Quart)

	Logo.Make(card, 38, UDim2.fromOffset(0, 8))
	label(card, { Position = UDim2.fromOffset(52, 6), Size = UDim2.fromOffset(240, 26), Text = title, Font = TITLE_FONT, TextSize = 24, TextColor3 = C.text })
	label(card, { Position = UDim2.fromOffset(53, 32), Size = UDim2.fromOffset(240, 14), Text = (subtitle or ""):upper(), Font = Enum.Font.BuilderSansBold, TextSize = 10, TextColor3 = C.sub })

	local track = Instance.new("Frame")
	track.Position = UDim2.fromOffset(0, 72); track.Size = UDim2.new(1, 0, 0, 2); track.BackgroundColor3 = C.track; track.BorderSizePixel = 0; track.Parent = card
	local fill = Instance.new("Frame")
	fill.Size = UDim2.fromScale(0, 1); fill.BackgroundColor3 = C.accent; fill.BorderSizePixel = 0; fill.Parent = track
	local status = label(card, { Position = UDim2.fromOffset(0, 82), Size = UDim2.new(1, -60, 0, 14), Text = "", Font = MONO, TextSize = 11, TextColor3 = C.sub })
	local pct = label(card, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 0, 0, 82), Size = UDim2.fromOffset(60, 14), Text = "0%",
		Font = MONO, TextSize = 11, TextColor3 = C.accent, TextXAlignment = Enum.TextXAlignment.Right })

	local shown, target = 0, 0
	task.spawn(function() -- the % counts up smoothly instead of jumping
		while gui.Parent do
			if shown < target then shown = math.min(target, shown + 3); pct.Text = shown .. "%" end
			task.wait(.015)
		end
	end)
	local function progress(f)
		tween(fill, .22, { Size = UDim2.fromScale(f, 1) }, Enum.EasingStyle.Quart)
		target = math.floor(f * 100 + .5)
	end

	task.wait(.3)
	local lp = Players.LocalPlayer
	local steps = {
		{ "Waiting for the game", function() return game:IsLoaded() end, 15 },
		{ "Finding your character", function() return lp.Character ~= nil end, 10 },
		{ "Loading interface", function() return lp:FindFirstChild("PlayerGui") ~= nil end, 10 },
	}
	for _, s in ipairs(extraSteps or {}) do table.insert(steps, s) end -- game-specific readiness checks: { "Label", cond, timeout }
	for i, s in ipairs(steps) do
		status.Text = s[1]:lower() .. "…"
		waitFor(s[2], s[3])
		progress(i / (#steps + 1))
		task.wait(.05)
	end
	status.Text = "ready"
	progress(1)
	task.wait(.4)

	tween(card, .3, { Position = UDim2.new(.5, 0, .5, 14), GroupTransparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	tween(dim, .35, { BackgroundTransparency = 1 })
	task.delay(.4, function() gui:Destroy() end)
end

return Loading
