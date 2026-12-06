-- Loading screen (Feyzi): the game stays visible behind a dim. In the middle: the Feyzi mark with a soft gradient halo that breathes,
-- the wordmark in the pink -> orange gradient, the version, a gradient progress bar with the %, and a small live console under it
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
	dim = Color3.fromRGB(6, 5, 9), text = Color3.fromRGB(244, 242, 247), sub = Color3.fromRGB(162, 159, 174), faint = Color3.fromRGB(106, 103, 120),
	track = Color3.fromRGB(40, 38, 52), a = Color3.fromRGB(255, 77, 128), b = Color3.fromRGB(255, 154, 84),
}
local BLACK_F = pickFont("MontserratBlack", Enum.Font.GothamBlack)
local MONO = pickFont("RobotoMono", Enum.Font.Code)
local MED = pickFont("BuilderSansMedium", Enum.Font.Gotham)

local function label(parent, props)
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1; l.TextXAlignment = Enum.TextXAlignment.Left
	for k, v in pairs(props) do l[k] = v end
	l.Parent = parent
	return l
end
local function gradient(parent, rot)
	local g = Instance.new("UIGradient"); g.Color = ColorSequence.new(C.a, C.b); g.Rotation = rot or 0; g.Parent = parent
	return g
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
	card.AnchorPoint = Vector2.new(.5, .5); card.Position = UDim2.new(.5, 0, .5, 14); card.Size = UDim2.fromOffset(340, 300)
	card.BackgroundTransparency = 1; card.BorderSizePixel = 0; card.GroupTransparency = 1; card.Parent = gui
	local cam = workspace.CurrentCamera
	local sc = Instance.new("UIScale"); sc.Scale = math.clamp((cam and cam.ViewportSize.Y or 800) / 900, .8, 1.25); sc.Parent = card
	tween(card, .5, { Position = UDim2.fromScale(.5, .5), GroupTransparency = 0 }, Enum.EasingStyle.Quart)

	-- the mark with a breathing gradient halo behind it
	local halo = Instance.new("Frame")
	halo.AnchorPoint = Vector2.new(.5, .5); halo.Position = UDim2.fromOffset(170, 44); halo.Size = UDim2.fromOffset(84, 84)
	halo.BackgroundColor3 = Color3.new(1, 1, 1); halo.BackgroundTransparency = .86; halo.BorderSizePixel = 0; halo.Parent = card
	Instance.new("UICorner", halo).CornerRadius = UDim.new(.32, 0)
	gradient(halo, 45)
	local ring = Instance.new("UIStroke"); ring.Thickness = 2; ring.Color = Color3.new(1, 1, 1); ring.Transparency = .6; ring.Parent = halo
	gradient(ring, 45)
	local mark = Logo.Make(card, 58); mark.AnchorPoint = Vector2.new(.5, .5); mark.Position = UDim2.fromOffset(170, 44)
	task.spawn(function()
		local up = true
		while gui.Parent do
			tween(halo, 1.1, { Size = UDim2.fromOffset(up and 96 or 84, up and 96 or 84), BackgroundTransparency = up and .92 or .86 }, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)
			tween(ring, 1.1, { Transparency = up and .85 or .6 }, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)
			up = not up
			task.wait(1.1)
		end
	end)

	local word = label(card, { Position = UDim2.fromOffset(0, 92), Size = UDim2.new(1, 0, 0, 38), Text = title, Font = BLACK_F, TextSize = 34, TextColor3 = Color3.new(1, 1, 1), TextXAlignment = Enum.TextXAlignment.Center })
	gradient(word, 0)
	label(card, { Position = UDim2.fromOffset(0, 130), Size = UDim2.new(1, 0, 0, 14), Text = subtitle or "", Font = MONO, TextSize = 11, TextColor3 = C.faint, TextXAlignment = Enum.TextXAlignment.Center })

	local track = Instance.new("Frame")
	track.Position = UDim2.fromOffset(30, 164); track.Size = UDim2.new(1, -60, 0, 4); track.BackgroundColor3 = C.track; track.BorderSizePixel = 0; track.Parent = card
	Instance.new("UICorner", track).CornerRadius = UDim.new(1, 0)
	local fill = Instance.new("Frame")
	fill.Size = UDim2.fromScale(0, 1); fill.BackgroundColor3 = Color3.new(1, 1, 1); fill.BorderSizePixel = 0; fill.Parent = track
	Instance.new("UICorner", fill).CornerRadius = UDim.new(1, 0)
	gradient(fill, 0)
	local pct = label(card, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -30, 0, 174), Size = UDim2.fromOffset(60, 14), Text = "0%", Font = MONO, TextSize = 11, TextColor3 = C.b, TextXAlignment = Enum.TextXAlignment.Right })
	local now = label(card, { Position = UDim2.fromOffset(30, 174), Size = UDim2.new(1, -120, 0, 14), Text = "", Font = MED, TextSize = 12, TextColor3 = C.sub })

	-- live console: the last 4 steps
	local con = Instance.new("Frame")
	con.Position = UDim2.fromOffset(30, 202); con.Size = UDim2.new(1, -60, 0, 88); con.BackgroundTransparency = 1; con.Parent = card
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
		conLine(('<font color="#8EE08A">✓</font> %s'):format(msg))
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
		local l = conLine('<font color="#6A6778">·</font> ' .. s[1]:lower())
		local t = os.clock()
		local ok = waitFor(s[2], s[3])
		local ms = math.floor((os.clock() - t) * 1000)
		l.Text = (ok and '<font color="#8EE08A">✓</font> ' or '<font color="#F06A5C">×</font> ') .. s[1]:lower() .. (' <font color="#6A6778">%d ms</font>'):format(ms)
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
