-- Utility: field of view + hold-to-zoom, anti-AFK, and a small info bar (fps, ping, players, police, time, your cash, what you
-- earned this session + per hour, session length).
-- Cash comes from the game's own player-data table (the one with money / globalTransferCooldown / personalVehicle, found once on the
-- heap with getgc), else a money-looking leaderstat. Earnings only count increases, so buying a car does not eat your session total.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")
local Stats = game:GetService("Stats")
local lp = Players.LocalPlayer

local U = {
	Fov = false, FovValue = 90, ZoomKey = Enum.KeyCode.C, ZoomFov = 30, Zooming = false,
	AntiAfk = true, Bar = false, BarParts = { Fps = true, Ping = true, Players = true, Police = true, Clock = true, Money = true, Earned = true, Session = true },
}

local BIND = "ScrdsxFov"
local gui, bar, barText
local conns = {}
local cur
local frames, fpsNow, lastFps = 0, 0, os.clock()

local function guiParent()
	local ok, h = pcall(function() return gethui and gethui() end)
	if ok and h then return h end
	ok, h = pcall(function() return game:GetService("CoreGui") end)
	if ok and h then return h end
	return lp:WaitForChild("PlayerGui")
end

-- FOV: set after the camera script each frame; zoom eases toward the zoom value while the key is held
local function step(dt)
	local cam = workspace.CurrentCamera
	if not cam then return end
	if not (U.Fov or U.Zooming) then cur = nil; return end
	local want = U.Zooming and U.ZoomFov or U.FovValue
	cur = cur or cam.FieldOfView
	cur = cur + (want - cur) * math.clamp(dt * (U.Zooming and 14 or 10), 0, 1)
	cam.FieldOfView = cur
end

local function policeCount()
	local n = 0
	for _, p in ipairs(Players:GetPlayers()) do
		if p.Team and p.Team.Name == "Police" then n = n + 1 end
	end
	return n
end

local function ping()
	local v
	pcall(function() v = Stats.Network.ServerStatsItem["Data Ping"]:GetValue() end)
	return v and math.floor(v + .5) or nil
end

-- MONEY ------------------------------------------------------------------------------------------------------------------------
local M = { data = nil, start = nil, last = nil, earned = 0, spent = 0, t0 = os.clock(), scanning = false, lastScan = -99, src = "none" }
U.Money = M
local function isData(t) return type(rawget(t, "money")) == "number" and rawget(t, "globalTransferCooldown") ~= nil end
local function scanData()
	if M.scanning or type(getgc) ~= "function" then return end
	M.scanning, M.lastScan = true, os.clock()
	task.spawn(function()
		local ok, heap = pcall(getgc, true)
		if ok then
			for i, t in ipairs(heap) do
				if i % 4000 == 0 then task.wait() end
				if type(t) == "table" and isData(t) then M.data = t; break end
			end
		end
		M.scanning = false
	end)
end
local MONEY_NAMES = { "money", "cash", "geld", "euro", "dollar", "balance" }
local function leaderMoney()
	local ls = lp:FindFirstChild("leaderstats")
	if not ls then return nil end
	for _, v in ipairs(ls:GetChildren()) do
		if v:IsA("ValueBase") and type(v.Value) == "number" then
			local n = v.Name:lower()
			for _, k in ipairs(MONEY_NAMES) do if n:find(k, 1, true) then return v.Value end end
		end
	end
	return nil
end
local function readMoney()
	local d = M.data
	if d and isData(d) then M.src = "data"; return d.money end
	M.data = nil
	local v = leaderMoney()
	if v then M.src = "leaderstats"; return v end
	if os.clock() - M.lastScan > 20 then scanData() end
	M.src = "none"
	return nil
end
-- runs twice a second whether the bar is shown or not, so the session total is right when you turn the bar on later
local function trackMoney()
	local v = readMoney()
	if not v then return end
	if not M.start then M.start, M.last, M.since = v, v, os.clock(); return end
	local d = v - M.last
	if d > 0 then M.earned = M.earned + d elseif d < 0 then M.spent = M.spent - d end
	M.last = v
end
function U.ResetSession() M.start, M.last, M.earned, M.spent, M.t0, M.since = nil, nil, 0, 0, os.clock(), nil end

local function num(n)
	n = math.floor(n + .5)
	local s = tostring(math.abs(n)):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
	return (n < 0 and "-" or "") .. s
end
local function short(n)
	if n >= 1e6 then return ("%.1fm"):format(n / 1e6) end
	if n >= 1e4 then return ("%.1fk"):format(n / 1e3) end
	return num(n)
end
local function dur(sec)
	sec = math.floor(sec)
	if sec >= 3600 then return ("%dh %02dm"):format(math.floor(sec / 3600), math.floor(sec % 3600 / 60)) end
	return ("%dm"):format(math.floor(sec / 60))
end

local function updateBar()
	if not (bar and U.Bar) then return end
	local t = {}
	local B = U.BarParts
	if B.Fps then t[#t + 1] = ("<b>%d</b> fps"):format(fpsNow) end
	if B.Ping then local p = ping(); if p then t[#t + 1] = ("<b>%d</b> ms"):format(p) end end
	if B.Players then t[#t + 1] = ("<b>%d</b> players"):format(#Players:GetPlayers()) end
	if B.Police then t[#t + 1] = ("<b><font color=\"#60AAFF\">%d</font></b> police"):format(policeCount()) end
	if B.Money and M.last then t[#t + 1] = ("<b>%s</b> cash"):format(num(M.last)) end
	if B.Earned and M.start then
		local e = ("<b><font color=\"#4CD98B\">+%s</font></b> session"):format(num(M.earned))
		local hrs = (os.clock() - (M.since or M.t0)) / 3600
		if hrs > 1 / 60 then e = e .. ("  <font color=\"#969CA8\">%s/h</font>"):format(short(M.earned / hrs)) end
		t[#t + 1] = e
	end
	if B.Session then t[#t + 1] = dur(os.clock() - M.t0) end
	if B.Clock then t[#t + 1] = os.date("%H:%M") end
	barText.Text = "<b><font color=\"#ECF0F6\">Feyzi</font></b>   " .. table.concat(t, "   <font color=\"#3A3F4A\">|</font>   ")
end

function U.SetBar(v)
	U.Bar = v
	if bar then bar.Visible = v end
	if v then updateBar() end
end

function U.Start()
	if gui then return end
	pcall(function() RunService:BindToRenderStep(BIND, Enum.RenderPriority.Camera.Value + 3, step) end)
	table.insert(conns, RunService.Heartbeat:Connect(function()
		frames = frames + 1
		local now = os.clock()
		if now - lastFps >= 0.5 then fpsNow = math.floor(frames / (now - lastFps) + .5); frames = 0; lastFps = now end
	end))
	table.insert(conns, UIS.InputBegan:Connect(function(i, gp)
		if i.UserInputType == Enum.UserInputType.Keyboard and i.KeyCode == U.ZoomKey and not UIS:GetFocusedTextBox() then U.Zooming = true end
	end))
	table.insert(conns, UIS.InputEnded:Connect(function(i)
		if i.UserInputType == Enum.UserInputType.Keyboard and i.KeyCode == U.ZoomKey then U.Zooming = false end
	end))
	-- anti-AFK: the game's idle kick listens for Roblox's Idled event; answering it with a click keeps us in
	table.insert(conns, lp.Idled:Connect(function()
		if not U.AntiAfk then return end
		pcall(function()
			local vu = game:GetService("VirtualUser")
			vu:CaptureController(); vu:ClickButton2(Vector2.new())
		end)
	end))

	gui = Instance.new("ScreenGui")
	gui.Name = tostring(math.random(1e6, 9e6)); gui.ResetOnSpawn = false; gui.IgnoreGuiInset = true; gui.DisplayOrder = 3
	gui.Parent = guiParent()
	bar = Instance.new("Frame")
	bar.AnchorPoint = Vector2.new(.5, 0); bar.Position = UDim2.new(.5, 0, 0, 12); bar.Size = UDim2.fromOffset(0, 30); bar.AutomaticSize = Enum.AutomaticSize.X
	bar.BackgroundColor3 = Color3.fromRGB(15, 18, 25); bar.BackgroundTransparency = .16; bar.BorderSizePixel = 0; bar.Visible = false; bar.Parent = gui
	Instance.new("UICorner", bar).CornerRadius = UDim.new(0, 9)
	local st = Instance.new("UIStroke"); st.Color = Color3.new(1, 1, 1); st.Transparency = .9; st.Thickness = 1; st.Parent = bar
	local pad = Instance.new("UIPadding"); pad.PaddingLeft = UDim.new(0, 16); pad.PaddingRight = UDim.new(0, 16); pad.Parent = bar
	barText = Instance.new("TextLabel")
	barText.BackgroundTransparency = 1; barText.Size = UDim2.fromOffset(0, 30); barText.AutomaticSize = Enum.AutomaticSize.X
	barText.RichText = true; barText.Font = Enum.Font.BuilderSansMedium; barText.TextSize = 13; barText.TextColor3 = Color3.fromRGB(190, 195, 205)
	barText.Text = ""; barText.Parent = bar
	task.spawn(function()
		while gui do
			task.wait(0.5)
			pcall(trackMoney)
			pcall(updateBar)
		end
	end)
	task.delay(3, function() if not M.data and not leaderMoney() then scanData() end end)
end

function U.Destroy()
	pcall(function() RunService:UnbindFromRenderStep(BIND) end)
	for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
	conns = {}
	if gui then pcall(function() gui:Destroy() end) end
	gui, bar, barText = nil, nil, nil
	U.Fov, U.Zooming = false, false
end

return U
