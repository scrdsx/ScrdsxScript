-- Loading screen (Feyzi 1.1): the game stays visible behind a dim. In the middle: a dark rounded card in the dashboard style with the
-- Feyzi mark, the wordmark, the version, a slim silver progress bar with the %, and a small live console under it
-- (every step with its time, a tick when done, a cross when it timed out). Driven by real readiness checks (about 1.2 s when the
-- game is ready). Every step also goes to the Feyzi log.
local TweenService = game:GetService("TweenService")
local Players = game:GetService("Players")
local Logo = __import("core/logo")
local Log = __import("core/log")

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

local function pickFont(n, fb) local ok, f = pcall(function() return Enum.Font[n] end); return (ok and f) or fb end
local C = {
	dim = Color3.fromRGB(5, 6, 9), text = Color3.fromRGB(236, 239, 244), sub = Color3.fromRGB(150, 156, 168), faint = Color3.fromRGB(98, 104, 116),
	track = Color3.fromRGB(255, 255, 255), a = Color3.fromRGB(194, 200, 210), b = Color3.fromRGB(236, 240, 246),
	top = Color3.fromRGB(17, 20, 28), bottom = Color3.fromRGB(14, 17, 24),
}
local BLACK_F = pickFont("BuilderSansExtraBold", Enum.Font.GothamBlack)
local MONO = pickFont("RobotoMono", Enum.Font.Code)
local MED = pickFont("BuilderSansMedium", Enum.Font.Gotham)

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
	tween(dim, .4, { BackgroundTransparency = .25 })

	local card = Instance.new("CanvasGroup")
	card.AnchorPoint = Vector2.new(.5, .5); card.Position = UDim2.new(.5, 0, .5, 14); card.Size = UDim2.fromOffset(340, 312)
	card.BackgroundColor3 = Color3.new(1, 1, 1); card.BackgroundTransparency = 0; card.BorderSizePixel = 0; card.GroupTransparency = 1; card.Parent = gui
	Instance.new("UICorner", card).CornerRadius = UDim.new(0, 18)
	local cg = Instance.new("UIGradient"); cg.Rotation = 90; cg.Color = ColorSequence.new(C.top, C.bottom); cg.Parent = card
	local cs = Instance.new("UIStroke"); cs.Color = Color3.new(1, 1, 1); cs.Transparency = .86; cs.ApplyStrokeMode = Enum.ApplyStrokeMode.Border; cs.Parent = card
	local cam = workspace.CurrentCamera
	local sc = Instance.new("UIScale"); sc.Scale = math.clamp((cam and cam.ViewportSize.Y or 800) / 900, .8, 1.25); sc.Parent = card
	tween(card, .5, { Position = UDim2.fromScale(.5, .5), GroupTransparency = 0 }, Enum.EasingStyle.Quart)

	-- the mark on a faint tile
	local tile = Instance.new("Frame")
	tile.AnchorPoint = Vector2.new(.5, .5); tile.Position = UDim2.fromOffset(170, 56); tile.Size = UDim2.fromOffset(58, 58)
	tile.BackgroundColor3 = Color3.new(1, 1, 1); tile.BackgroundTransparency = .93; tile.BorderSizePixel = 0; tile.Parent = card
	Instance.new("UICorner", tile).CornerRadius = UDim.new(0, 16)
	local ts = Instance.new("UIStroke"); ts.Color = Color3.new(1, 1, 1); ts.Transparency = .92; ts.ApplyStrokeMode = Enum.ApplyStrokeMode.Border; ts.Parent = tile
	local mark = Logo.Make(card, 30); mark.AnchorPoint = Vector2.new(.5, .5); mark.Position = UDim2.fromOffset(170, 56)
	pcall(function() if mark:IsA("ImageLabel") then mark.ImageColor3 = C.b else mark.TextColor3 = C.b end end)

	label(card, { Position = UDim2.fromOffset(0, 96), Size = UDim2.new(1, 0, 0, 34), Text = title, Font = BLACK_F, TextSize = 30, TextColor3 = C.text, TextXAlignment = Enum.TextXAlignment.Center })
	label(card, { Position = UDim2.fromOffset(0, 132), Size = UDim2.new(1, 0, 0, 14), Text = subtitle or "", Font = MED, TextSize = 12, TextColor3 = C.faint, TextXAlignment = Enum.TextXAlignment.Center })

	local track = Instance.new("Frame")
	track.Position = UDim2.fromOffset(30, 168); track.Size = UDim2.new(1, -60, 0, 4); track.BackgroundColor3 = C.track; track.BackgroundTransparency = .9; track.BorderSizePixel = 0; track.Parent = card
	Instance.new("UICorner", track).CornerRadius = UDim.new(1, 0)
	local fill = Instance.new("Frame")
	fill.Size = UDim2.fromScale(0, 1); fill.BackgroundColor3 = C.a; fill.BorderSizePixel = 0; fill.Parent = track
	Instance.new("UICorner", fill).CornerRadius = UDim.new(1, 0)
	local pct = label(card, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -30, 0, 180), Size = UDim2.fromOffset(60, 14), Text = "0%", Font = MED, TextSize = 12, TextColor3 = C.sub, TextXAlignment = Enum.TextXAlignment.Right })
	local now = label(card, { Position = UDim2.fromOffset(30, 180), Size = UDim2.new(1, -120, 0, 14), Text = "", Font = MED, TextSize = 12, TextColor3 = C.text })

	-- live console: the last 4 steps
	local con = Instance.new("Frame")
	con.Position = UDim2.fromOffset(30, 210); con.Size = UDim2.new(1, -60, 0, 88); con.BackgroundTransparency = 1; con.Parent = card
	local lay = Instance.new("UIListLayout"); lay.Padding = UDim.new(0, 3); lay.SortOrder = Enum.SortOrder.LayoutOrder; lay.Parent = con
	local n = 0
	local function conLine(textv)
		n = n + 1
		local l = label(con, { Size = UDim2.new(1, 0, 0, 16), Text = textv, Font = MONO, TextSize = 11, TextColor3 = C.sub, RichText = true, LayoutOrder = n, TextTransparency = 1 })
		tween(l, .25, { TextTransparency = 0 })
		local kids = {}
		for _, c in ipairs(con:GetChildren()) do if c:IsA("TextLabel") then kids[#kids + 1] = c end end
		table.sort(kids, function(x, y) return x.LayoutOrder < y.LayoutOrder end)
		for i = 1, #kids - 4 do kids[i]:Destroy() end
		return l
	end

	local shown, target = 0, 0
	task.spawn(function() -- the % counts up smoothly instead of jumping
		while gui.Parent do
			if shown < target then shown = math.min(target, shown + 2); pct.Text = shown .. "%" end
			task.wait(.015)
		end
	end)
	local function progress(f)
		tween(fill, .25, { Size = UDim2.fromScale(f, 1) }, Enum.EasingStyle.Quart)
		target = math.floor(f * 100 + .5)
	end

	local env = getgenv and getgenv() or _G
	local li = env.FeyziLoad
	if type(li) == "table" and li.modules then
		local msg = ("fetched %d modules in %d ms"):format(li.modules, li.ms or 0)
		conLine(('<font color="#4CD98B">✓</font> %s'):format(msg))
		Log.Ok("loader", msg .. (li.commit and (" (commit " .. li.commit .. ")") or "") .. (li.source and (" from " .. li.source) or ""))
	end
	progress(.1)
	task.wait(.25)
	local lp = Players.LocalPlayer
	local steps = {
		{ "Waiting for the game", function() return game:IsLoaded() end, 15 },
		{ "Finding your character", function() return lp.Character ~= nil end, 10 },
		{ "Loading interface", function() return lp:FindFirstChild("PlayerGui") ~= nil end, 10 },
	}
	for _, s in ipairs(extraSteps or {}) do table.insert(steps, s) end -- game-specific readiness checks: { "Label", cond, timeout }
	for i, s in ipairs(steps) do
		now.Text = s[1] .. "…"
		local l = conLine('<font color="#626874">·</font> ' .. s[1]:lower())
		local t = os.clock()
		local ok = waitFor(s[2], s[3])
		local ms = math.floor((os.clock() - t) * 1000)
		l.Text = (ok and '<font color="#4CD98B">✓</font> ' or '<font color="#FF5A6A">×</font> ') .. s[1]:lower() .. (' <font color="#626874">%d ms</font>'):format(ms)
		if ok then Log.Ok("startup", ("%s (%d ms)"):format(s[1], ms)) else Log.Warn("startup", ("%s timed out after %d s"):format(s[1], s[3])) end
		progress(.1 + .9 * i / (#steps + 1))
		task.wait(.05)
	end
	now.Text = "Ready"
	progress(1)
	task.wait(.45)

	tween(card, .3, { Position = UDim2.new(.5, 0, .5, -10), GroupTransparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	tween(dim, .35, { BackgroundTransparency = 1 })
	task.delay(.4, function() gui:Destroy() end)
end

return Loading
