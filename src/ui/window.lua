-- UI window (Feyzi): no single window. A dock at the top centre (logo, wordmark, version, search, fps / ping, layout reset, close)
-- and one floating panel per tab, laid out in a grid on first start. Panels are dragged by their header, folded with a click on it,
-- and remember where you put them (ScrdsxScript/feyzi_layout.json). Modules are rows in the panels; their settings fold open
-- underneath. Plus search, toasts, the gradient module list, show / hide / scale / blur, config get / apply and theme switching.
-- Nothing here runs per frame.
local UIS = game:GetService("UserInputService")
local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")
local TextService = game:GetService("TextService")
local HttpService = game:GetService("HttpService")
local Stats = game:GetService("Stats")
local Logo = __import("core/logo")
local Icons = __import("core/icons")
local Sfx = __import("core/sfx")
local Log = __import("core/log")
local Theme = __import("ui/theme")
local B = __import("ui/base")
local T = B.T
local tween, new, corner, pad, bind, mkStroke, text, grad = B.tween, B.new, B.corner, B.pad, B.bind, B.mkStroke, B.text, B.grad
local WHITE, BLACK = B.WHITE, B.BLACK
local guiParent, colorHex, hexColor = B.guiParent, B.colorHex, B.hexColor

local PW, GAP, HEAD = 236, 12, 40 -- panel width, gap between panels, panel header height
local TOP = 76                    -- first panel row starts under the dock
local LAYOUT_FILE = "ScrdsxScript/feyzi_layout.json"

local UI = {}
UI.__index = UI

local function readLayout()
	local ok, d = pcall(function()
		if isfile and readfile and isfile(LAYOUT_FILE) then return HttpService:JSONDecode(readfile(LAYOUT_FILE)) end
	end)
	return (ok and type(d) == "table") and d or {}
end

function UI.new(opts)
	opts = opts or {}
	local self = setmetatable({
		tabs = {}, rows = {}, sections = {}, conns = {}, flags = {}, binds = {}, modules = {}, visible = true,
		baseScale = 1, autoScale = 1, blurSize = 0, arrayOn = true, title = opts.Title or "Window", layout = readLayout(), topZ = 2,
	}, UI)

	local gui = new("ScreenGui", {
		Name = tostring(math.random(1e6, 9e6)), ResetOnSpawn = false, IgnoreGuiInset = true, ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = 999,
	})
	pcall(function() if syn and syn.protect_gui then syn.protect_gui(gui) end end)
	gui.Parent = guiParent()
	self.gui = gui

	-- a soft dim over the game while the menu is open (fades, not scaled)
	self.dimmer = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = BLACK, BackgroundTransparency = 1, BorderSizePixel = 0, Parent = gui })
	local holder = new("Frame", { Name = "Root", AnchorPoint = Vector2.new(.5, .5), Position = UDim2.fromScale(.5, .5), Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Parent = gui })
	self.root = holder
	self.window = holder
	pcall(function()
		local b = Instance.new("BlurEffect")
		b.Name = "FeyziBlur"; b.Size = 0; b.Parent = Lighting
		self.blur = b
	end)
	self.scale = new("UIScale", { Scale = .97, Parent = holder })
	do
		local cam = workspace.CurrentCamera
		local vh = cam and cam.ViewportSize.Y or 800
		self.autoScale = math.clamp(vh / 900, 0.8, 1.25)
		self.baseScale = self.autoScale
	end
	-- the holder is sized 1/scale so that, once scaled, it covers the screen exactly (panel offsets are in unscaled pixels)
	holder.Size = UDim2.fromScale(1 / self.baseScale, 1 / self.baseScale)
	self.desk = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Parent = holder })

	-- DOCK ------------------------------------------------------------------------------------------------------------------------
	local dock = new("Frame", { AnchorPoint = Vector2.new(.5, 0), Position = UDim2.new(.5, 0, 0, 16), Size = UDim2.fromOffset(0, 46), AutomaticSize = Enum.AutomaticSize.X, BorderSizePixel = 0, ZIndex = 5, Parent = holder }, { corner(14), pad(8, 8, 0, 0) })
	bind(self, dock, "BackgroundColor3", "panel")
	mkStroke(self, "stroke", 0).Parent = dock
	new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, VerticalAlignment = Enum.VerticalAlignment.Center, Padding = UDim.new(0, 10), SortOrder = Enum.SortOrder.LayoutOrder, Parent = dock })
	local lg = Logo.Make(dock, 30); lg.LayoutOrder = 1
	local word = new("TextLabel", { BackgroundTransparency = 1, Size = UDim2.fromOffset(0, 46), AutomaticSize = Enum.AutomaticSize.X, Text = self.title, Font = T.black, TextSize = 19, TextColor3 = WHITE, LayoutOrder = 2, Parent = dock })
	grad(self, word, 0)
	local ver = new("Frame", { Size = UDim2.fromOffset(0, 20), AutomaticSize = Enum.AutomaticSize.X, BorderSizePixel = 0, LayoutOrder = 3, Parent = dock }, { corner(6), pad(7, 7, 0, 0) })
	bind(self, ver, "BackgroundColor3", "elem")
	local verL = text(self, opts.Version or "", 10, "sub", T.mono); verL.Size = UDim2.fromOffset(0, 20); verL.AutomaticSize = Enum.AutomaticSize.X; verL.TextWrapped = false; verL.Parent = ver
	local function divider(order) bind(self, new("Frame", { Size = UDim2.fromOffset(1, 22), BorderSizePixel = 0, LayoutOrder = order, Parent = dock }), "BackgroundColor3", "stroke") end
	divider(4)

	local sb = new("Frame", { Size = UDim2.fromOffset(230, 30), BorderSizePixel = 0, LayoutOrder = 5, Parent = dock }, { corner(9) })
	bind(self, sb, "BackgroundColor3", "bg")
	local sbStroke = mkStroke(self, "stroke", 0); sbStroke.Parent = sb
	local glass = text(self, "⌕", 15, "dim", T.bold, Enum.TextXAlignment.Center); glass.Position = UDim2.fromOffset(5, 0); glass.Size = UDim2.fromOffset(22, 30); glass.TextWrapped = false; glass.Parent = sb
	local box = new("TextBox", {
		BackgroundTransparency = 1, Size = UDim2.new(1, -56, 1, 0), Position = UDim2.fromOffset(28, 0), Text = "", PlaceholderText = "Search everything…", ClearTextOnFocus = false,
		Font = T.font, TextSize = 13, TextXAlignment = Enum.TextXAlignment.Left, ClipsDescendants = true, Parent = sb,
	})
	bind(self, box, "TextColor3", "text"); bind(self, box, "PlaceholderColor3", "dim")
	local hint = text(self, "/", 11, "dim", T.mono, Enum.TextXAlignment.Center); hint.AnchorPoint = Vector2.new(1, .5); hint.Position = UDim2.new(1, -8, .5, 0); hint.Size = UDim2.fromOffset(16, 16); hint.TextWrapped = false; hint.Parent = sb
	self.searchBox = box
	box.Focused:Connect(function() tween(sbStroke, .15, { Color = T.accent }); tween(glass, .15, { TextColor3 = T.accent }); hint.Visible = false end)
	box.FocusLost:Connect(function() tween(sbStroke, .15, { Color = T.stroke }); tween(glass, .15, { TextColor3 = T.dim }); hint.Visible = box.Text == "" end)
	box:GetPropertyChangedSignal("Text"):Connect(function() self:_search(box.Text) end)

	local statL = text(self, "-- fps", 11, "sub", T.mono); statL.Size = UDim2.fromOffset(0, 46); statL.AutomaticSize = Enum.AutomaticSize.X; statL.TextWrapped = false; statL.LayoutOrder = 6; statL.Parent = dock
	statL.RichText = true
	do
		local frames = 0
		table.insert(self.conns, RunService.Heartbeat:Connect(function() frames = frames + 1 end))
		task.spawn(function()
			local last = os.clock()
			while self.gui and self.gui.Parent do
				task.wait(1)
				local now = os.clock()
				local fps = math.floor(frames / math.max(now - last, 1e-3) + .5)
				frames, last = 0, now
				self.fps = fps
				if self.visible then
					local ping
					pcall(function() ping = math.floor(Stats.Network.ServerStatsItem["Data Ping"]:GetValue() + .5) end)
					local c = fps >= 50 and "#8EE08A" or (fps >= 30 and "#F0C060" or "#F06A5C")
					statL.Text = ('<font color="%s">●</font> %d fps'):format(c, fps) .. (ping and ("  %d ms"):format(ping) or "")
				end
			end
		end)
	end
	divider(7)
	local function dockButton(order, glyph, tip, onClick, danger)
		local b = new("TextButton", { Size = UDim2.fromOffset(30, 30), BorderSizePixel = 0, AutoButtonColor = false, Text = "", LayoutOrder = order, Parent = dock }, { corner(9) })
		bind(self, b, "BackgroundColor3", "elem")
		local l = text(self, glyph, 15, "sub", T.bold, Enum.TextXAlignment.Center); l.Size = UDim2.fromScale(1, 1); l.TextWrapped = false; l.Parent = b
		b.MouseEnter:Connect(function()
			tween(b, .12, { BackgroundColor3 = danger and Color3.fromRGB(214, 66, 84) or T.hover }); tween(l, .12, { TextColor3 = WHITE })
			if tip then self:_tip(b, tip) end
		end)
		b.MouseLeave:Connect(function() tween(b, .12, { BackgroundColor3 = T.elem }); tween(l, .12, { TextColor3 = T.sub }); self:_tip(nil) end)
		b.MouseButton1Click:Connect(function() Sfx.Play("click"); onClick() end)
		return b
	end
	dockButton(8, "▦", "Fold / unfold every panel", function() self:FoldAll() end)
	dockButton(9, "↺", "Reset panel layout", function() self:ResetLayout() end)
	dockButton(10, "×", "Hide (RightShift)", function() self:SetVisible(false) end, true)
	self.dock = dock

	-- small tooltip under dock buttons
	local tip = new("Frame", { AnchorPoint = Vector2.new(.5, 0), Size = UDim2.fromOffset(0, 24), AutomaticSize = Enum.AutomaticSize.X, BorderSizePixel = 0, Visible = false, ZIndex = 40, Parent = gui }, { corner(7), pad(9, 9, 0, 0) })
	bind(self, tip, "BackgroundColor3", "elem"); mkStroke(self, "off", 0).Parent = tip
	local tipL = text(self, "", 11, "text", T.semi); tipL.Size = UDim2.fromOffset(0, 24); tipL.AutomaticSize = Enum.AutomaticSize.X; tipL.TextWrapped = false; tipL.ZIndex = 41; tipL.Parent = tip
	self.tipF, self.tipL = tip, tipL

	-- OVERLAY (dropdown lists, colour popups) ----------------------------------------------------------------------------
	self.overlay = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 50, Parent = gui })
	self.panel = { mod = nil }

	-- TOASTS (bottom centre, newest at the bottom) + MODULE LIST (top right) ------------------------------------------------------
	self.toasts = new("Frame", { AnchorPoint = Vector2.new(.5, 1), Position = UDim2.new(.5, 0, 1, -26), Size = UDim2.fromOffset(420, 420), BackgroundTransparency = 1, Parent = gui })
	new("UIListLayout", { Padding = UDim.new(0, 8), HorizontalAlignment = Enum.HorizontalAlignment.Center, VerticalAlignment = Enum.VerticalAlignment.Bottom, SortOrder = Enum.SortOrder.LayoutOrder, Parent = self.toasts })
	self.toastN = 0
	self.array = new("Frame", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -10, 0, 10), Size = UDim2.fromOffset(320, 700), BackgroundTransparency = 1, Parent = gui })
	new("UIListLayout", { HorizontalAlignment = Enum.HorizontalAlignment.Right, SortOrder = Enum.SortOrder.LayoutOrder, Parent = self.array })

	-- drag (one handler for every panel header)
	table.insert(self.conns, UIS.InputChanged:Connect(function(i)
		local d = self.drag
		if d and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then
			local s = self:_s()
			local dx, dy = (i.Position.X - d.start.X) / s, (i.Position.Y - d.start.Y) / s
			if math.abs(dx) + math.abs(dy) > 3 then d.moved = true end
			if d.moved then d.tab.frame.Position = UDim2.fromOffset(d.ox + dx, d.oy + dy) end
		end
	end))
	table.insert(self.conns, UIS.InputEnded:Connect(function(i)
		local d = self.drag
		if d and (i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch) then
			self.drag = nil
			if d.moved then
				d.tab.placed = true
				self:_saveLayout()
			else
				self:_fold(d.tab, not d.tab.folded)
			end
		end
	end))
	-- the screen changed size: panels that were never moved flow again
	pcall(function()
		table.insert(self.conns, gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(function() self:_queueLayout() end))
	end)

	self:_fade(true)
	tween(self.scale, .4, { Scale = self.baseScale }, Enum.EasingStyle.Quint)
	task.delay(.5, function() if self.gui.Parent then self:_layout() end end)
	Sfx.Preload()
	task.delay(.1, function() Sfx.Play("open") end)
	return self
end

function UI:_s() local s = self.scale and self.scale.Scale or 1; return s > 0 and s or 1 end

function UI:_tip(btn, str)
	if not btn then self.tipF.Visible = false; return end
	self.tipL.Text = str
	local a, z = btn.AbsolutePosition, btn.AbsoluteSize
	self.tipF.Position = UDim2.fromOffset(a.X + z.X / 2, a.Y + z.Y + 8)
	self.tipF.Visible = true
end

function UI:_fade(open)
	tween(self.dimmer, open and .3 or .2, { BackgroundTransparency = open and .55 or 1 })
	if self.blur then tween(self.blur, .3, { Size = open and self.blurSize or 0 }) end
end

-- PANELS ----------------------------------------------------------------------------------------------------------------------
-- opts: { Icon = n, Section = "Combat" }. One floating panel: header (icon, name, "on / total", fold arrow) with a gradient hairline,
-- then a scrolling body that grows with its content up to a cap.
function UI:Tab(name, opts)
	opts = opts or {}
	local idx = #self.tabs + 1
	local tab
	local frame = new("Frame", { Size = UDim2.fromOffset(PW, HEAD), BorderSizePixel = 0, ZIndex = 2, Parent = self.desk }, { corner(12) })
	bind(self, frame, "BackgroundColor3", "panel")
	local fst = mkStroke(self, "stroke", 0); fst.Parent = frame
	local head = new("TextButton", { Size = UDim2.new(1, 0, 0, HEAD), BackgroundTransparency = 1, AutoButtonColor = false, Text = "", Parent = frame })
	local ico = opts.Icon and Icons.Make(head, opts.Icon, 16, UDim2.new(0, 14, .5, 0))
	if ico then ico.AnchorPoint = Vector2.new(0, .5); ico.ImageColor3 = WHITE; grad(self, ico, 45) end
	local nameL = text(self, name, 14, "text", T.title); nameL.Position = UDim2.fromOffset(ico and 38 or 14, 0); nameL.Size = UDim2.new(1, -110, 1, 0); nameL.TextWrapped = false; nameL.TextTruncate = Enum.TextTruncate.AtEnd; nameL.Parent = head
	local countL = text(self, "", 11, "dim", T.mono, Enum.TextXAlignment.Right); countL.AnchorPoint = Vector2.new(1, 0); countL.Position = UDim2.new(1, -34, 0, 0); countL.Size = UDim2.fromOffset(60, HEAD); countL.TextWrapped = false; countL.RichText = true; countL.Parent = head
	local chev = text(self, "▾", 12, "dim", T.bold, Enum.TextXAlignment.Center); chev.AnchorPoint = Vector2.new(1, .5); chev.Position = UDim2.new(1, -10, .5, 0); chev.Size = UDim2.fromOffset(18, 18); chev.TextWrapped = false; chev.Parent = head
	local line = new("Frame", { Position = UDim2.fromOffset(12, HEAD - 1), Size = UDim2.new(1, -24, 0, 1), BackgroundColor3 = WHITE, BorderSizePixel = 0, Parent = frame })
	grad(self, line, 0, NumberSequence.new({ NumberSequenceKeypoint.new(0, .1), NumberSequenceKeypoint.new(.6, .75), NumberSequenceKeypoint.new(1, 1) }))

	local body = new("ScrollingFrame", {
		Position = UDim2.fromOffset(0, HEAD), Size = UDim2.new(1, 0, 0, 0), BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 2,
		AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new(), ScrollingDirection = Enum.ScrollingDirection.Y, Parent = frame,
	})
	bind(self, body, "ScrollBarImageColor3", "off")
	local page = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, Parent = body }, { pad(6, 6, 6, 8) })
	local lay = new("UIListLayout", { Padding = UDim.new(0, 2), SortOrder = Enum.SortOrder.LayoutOrder, Parent = page })

	tab = { name = name, frame = frame, head = head, page = page, body = body, header = nameL, win = self, index = idx, section = opts.Section, modCount = 0, onCount = 0, folded = false, maxH = 320 }
	tab.refreshBadge = function()
		if tab.modCount > 0 then
			countL.Text = tab.onCount > 0 and ('<font color="%s">%d</font>/%d'):format(colorHex(T.accent), tab.onCount, tab.modCount) or ("0/" .. tab.modCount)
		else countL.Text = "" end
	end
	tab.resize = function()
		local h = tab.folded and 0 or math.min(lay.AbsoluteContentSize.Y / self:_s() + 14, tab.maxH)
		body.Size = UDim2.new(1, 0, 0, h)
		frame.Size = UDim2.fromOffset(PW, HEAD + h)
		line.Visible = not tab.folded
		chev.Rotation = tab.folded and -90 or 0
	end
	lay:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(tab.resize)
	setmetatable(tab, { __index = UI.TabMethods })
	table.insert(self.tabs, tab)

	head.InputBegan:Connect(function(i)
		if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
			self.topZ = self.topZ + 1
			frame.ZIndex = self.topZ
			self:_closePopup()
			self.drag = { tab = tab, start = i.Position, ox = frame.Position.X.Offset, oy = frame.Position.Y.Offset, moved = false }
		end
	end)
	head.MouseEnter:Connect(function() tween(fst, .15, { Color = T.off }) end)
	head.MouseLeave:Connect(function() tween(fst, .2, { Color = T.stroke }) end)

	local saved = self.layout[name]
	if type(saved) == "table" and tonumber(saved.x) and tonumber(saved.y) then
		frame.Position = UDim2.fromOffset(tonumber(saved.x), tonumber(saved.y))
		tab.placed = true
		tab.folded = saved.f == true
	end
	tab.resize()
	self:_queueLayout()
	return tab
end

function UI:_queueLayout()
	if self._lq then return end
	self._lq = true
	task.defer(function() self._lq = false; self:_layout() end)
end

-- default grid: as many columns as fit, rows under the dock; each body may grow to share the height left. Moved panels stay put.
function UI:_layout()
	local s = self.baseScale > 0 and self.baseScale or 1
	local vs = self.gui.AbsoluteSize
	local vw, vh = vs.X / s, vs.Y / s
	local n = #self.tabs
	if n == 0 then return end
	local cols = math.max(1, math.min(n, math.floor((vw - 24 + GAP) / (PW + GAP))))
	local rows = math.ceil(n / cols)
	local cellH = (vh - TOP - 16) / rows
	local maxH = math.clamp(cellH - HEAD - GAP, 120, 460)
	local x0 = (vw - (cols * PW + (cols - 1) * GAP)) / 2
	for i, t in ipairs(self.tabs) do
		t.maxH = math.max(maxH, 160)
		if not t.placed then
			local c, r = (i - 1) % cols, math.floor((i - 1) / cols)
			t.frame.Position = UDim2.fromOffset(math.floor(x0 + c * (PW + GAP)), math.floor(TOP + r * cellH))
		end
		t.resize()
	end
end

function UI:_saveLayout()
	local out = {}
	for _, t in ipairs(self.tabs) do
		if t.placed or t.folded then out[t.name] = { x = t.frame.Position.X.Offset, y = t.frame.Position.Y.Offset, f = t.folded } end
	end
	self.layout = out
	pcall(function()
		if writefile then
			pcall(function() if makefolder then makefolder("ScrdsxScript") end end)
			writefile(LAYOUT_FILE, HttpService:JSONEncode(out))
		end
	end)
end

function UI:_fold(tab, v)
	tab.folded = v
	Sfx.Play("tab", .6)
	tab.resize()
	tab.placed = true
	self:_saveLayout()
end

function UI:FoldAll()
	local anyOpen = false
	for _, t in ipairs(self.tabs) do if not t.folded then anyOpen = true end end
	for _, t in ipairs(self.tabs) do t.folded = anyOpen; t.resize() end
	self:_saveLayout()
end

function UI:ResetLayout()
	for _, t in ipairs(self.tabs) do t.placed = false; t.folded = false end
	self.layout = {}
	pcall(function() if delfile and isfile and isfile(LAYOUT_FILE) then delfile(LAYOUT_FILE) end end)
	self:_layout()
	self:Notify("Panel layout reset", 2, "info")
end

-- old API (single-window versions): selecting a tab brings its panel to the front and unfolds it
function UI:Select(tab)
	self.topZ = self.topZ + 1
	tab.frame.ZIndex = self.topZ
	if tab.folded then self:_fold(tab, false) end
end
function UI:OpenPanel(mod) if mod and mod.setOpen then mod.setOpen(true) end end
function UI:ClosePanel() end

-- SEARCH ----------------------------------------------------------------------------------------------------------------------
-- hides everything that does not match; panels with no match fade out of the way, folded panels with a match open while searching
function UI:_search(q)
	q = q:lower():gsub("^%s+", ""):gsub("%s+$", "")
	if q == "" then
		for _, r in ipairs(self.rows) do r.frame.Visible = true end
		for _, sec in ipairs(self.sections) do
			if sec.collapsed then for _, fr in ipairs(sec.rows) do fr.Visible = false end end
		end
		for _, t in ipairs(self.tabs) do t.frame.Visible = true; t.searching = false; t.resize() end
		return
	end
	self:_closePopup()
	local hits = {}
	for _, r in ipairs(self.rows) do
		if r.keep then r.frame.Visible = true
		else
			local m = r.name:find(q, 1, true) ~= nil or r.tab.name:lower():find(q, 1, true) ~= nil
			r.frame.Visible = m
			if m then hits[r.tab] = true end
		end
	end
	for _, t in ipairs(self.tabs) do
		t.frame.Visible = hits[t] == true
		if hits[t] and t.folded then t.folded = false; t.searching = true end
		t.resize()
	end
end

-- TOASTS ----------------------------------------------------------------------------------------------------------------------
local KINDS = {
	info = { color = nil, sound = "notify", title = "Feyzi", glyph = "i" },
	success = { color = Color3.fromRGB(120, 220, 140), sound = "success", title = "Done", glyph = "✓" },
	warn = { color = Color3.fromRGB(255, 120, 96), sound = "warn", title = "Heads up", glyph = "!" },
}
local function guessKind(textv)
	local l = textv:lower()
	if l:find("not found", 1, true) or l:find("failed", 1, true) or l:find("error", 1, true) or l:find("nothing", 1, true) or l:find("no pickup", 1, true)
		or l:find("changed its", 1, true) or l:find("missing", 1, true) or l:find("can't", 1, true) or l:find("cannot", 1, true) or l:find("no item", 1, true)
		or l:find("police nearby", 1, true) then return "warn" end
	if l:find("learned", 1, true) or l:find("picked up", 1, true) or l:find("loaded", 1, true) or l:find("restored", 1, true) or l:find("applied", 1, true)
		or l:find("saved", 1, true) or l:find(" on", 1, true) or l:find("normal", 1, true) then return "success" end
	return "info"
end

-- a dark card at the bottom centre: a round badge with the kind's glyph, a small title, the message, and a gradient timer line.
-- Rises in, fades out. Every toast is also written to the log.
function UI:Notify(str, seconds, kind)
	str = tostring(str)
	kind = KINDS[kind or ""] and kind or guessKind(str)
	local K = KINDS[kind]
	seconds = seconds or 3
	Log.Add(kind == "warn" and "warn" or "info", "toast", str)
	Sfx.Play(K.sound, .7)
	self.toastN = (self.toastN or 0) + 1
	local slot = new("Frame", { Size = UDim2.fromOffset(0, 0), AutomaticSize = Enum.AutomaticSize.XY, BackgroundTransparency = 1, LayoutOrder = self.toastN, Parent = self.toasts })
	-- toasts are short-lived: plain colours, no theme binds (binds would pile up for every toast ever shown)
	local card = new("CanvasGroup", { Position = UDim2.fromOffset(0, 16), Size = UDim2.fromOffset(0, 0), AutomaticSize = Enum.AutomaticSize.XY, BackgroundColor3 = T.panel, BorderSizePixel = 0, GroupTransparency = 1, Parent = slot }, { corner(12), pad(12, 18, 10, 12) })
	new("UIStroke", { Color = T.stroke, Thickness = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Parent = card })
	new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, VerticalAlignment = Enum.VerticalAlignment.Center, Padding = UDim.new(0, 11), SortOrder = Enum.SortOrder.LayoutOrder, Parent = card })
	local badge = new("Frame", { Size = UDim2.fromOffset(24, 24), BackgroundColor3 = K.color or WHITE, BorderSizePixel = 0, LayoutOrder = 1, Parent = card }, { corner(12) })
	if not K.color then new("UIGradient", { Rotation = 45, Color = ColorSequence.new(T.gradA, T.gradB), Parent = badge }) end
	new("TextLabel", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Text = K.glyph, Font = T.bold, TextSize = 13, TextColor3 = T.bg, Parent = badge })
	local col = new("Frame", { Size = UDim2.fromOffset(0, 0), AutomaticSize = Enum.AutomaticSize.XY, BackgroundTransparency = 1, LayoutOrder = 2, Parent = card })
	new("UIListLayout", { Padding = UDim.new(0, 1), SortOrder = Enum.SortOrder.LayoutOrder, Parent = col })
	new("TextLabel", { BackgroundTransparency = 1, Size = UDim2.fromOffset(0, 13), AutomaticSize = Enum.AutomaticSize.X, Text = K.title:upper(), Font = T.bold, TextSize = 10, TextColor3 = T.dim, TextXAlignment = Enum.TextXAlignment.Left, LayoutOrder = 1, Parent = col })
	local l = new("TextLabel", { BackgroundTransparency = 1, Size = UDim2.fromOffset(0, 17), AutomaticSize = Enum.AutomaticSize.XY, Text = str, Font = T.font, TextSize = 13, TextColor3 = T.text,
		TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Left, LayoutOrder = 2, Parent = col })
	new("UISizeConstraint", { MaxSize = Vector2.new(330, 200), Parent = l })
	local bar = new("Frame", { AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 14, 1, 0), Size = UDim2.new(1, -28, 0, 2), BackgroundColor3 = K.color or WHITE, BorderSizePixel = 0, Parent = slot }, { corner(1) })
	if not K.color then new("UIGradient", { Color = ColorSequence.new(T.gradA, T.gradB), Parent = bar }) end
	bar.BackgroundTransparency = 1
	tween(card, .32, { Position = UDim2.fromOffset(0, 0), GroupTransparency = 0 }, Enum.EasingStyle.Quart)
	tween(bar, .3, { BackgroundTransparency = .2 })
	task.delay(.05, function() tween(bar, seconds, { Size = UDim2.new(0, 0, 0, 2) }, Enum.EasingStyle.Linear) end)
	task.delay(seconds, function()
		if not slot.Parent then return end
		bar.Visible = false
		tween(card, .22, { Position = UDim2.fromOffset(0, 10), GroupTransparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		task.wait(.24)
		pcall(function() slot:Destroy() end)
	end)
	return l
end

-- MODULE LIST (HUD) -----------------------------------------------------------------------------------------------------------
-- every module that is on, longest first, top right. Each name is tinted along the accent gradient from top to bottom, on a dark
-- strip with a gradient edge on the right. Rebuilt only when a module changes (never per frame).
function UI:_refreshArray()
	local arr = self.array
	if not arr then return end
	for _, c in ipairs(arr:GetChildren()) do if c:IsA("Frame") then c:Destroy() end end
	if not self.arrayOn then return end
	local list = {}
	for _, m in ipairs(self.modules) do
		if m.get() and not m.hidden then
			local w = 0
			pcall(function() w = TextService:GetTextSize(m.name, 14, T.semi, Vector2.new(1000, 40)).X end)
			list[#list + 1] = { name = m.name, w = w }
		end
	end
	table.sort(list, function(a, b) return a.w > b.w end)
	local n = #list
	for i, e in ipairs(list) do
		local t = n > 1 and (i - 1) / (n - 1) or 0
		local c = T.gradA:Lerp(T.gradB, t)
		local r = new("Frame", { Size = UDim2.fromOffset(e.w + 22, 22), BackgroundColor3 = T.bg, BackgroundTransparency = .35, BorderSizePixel = 0, LayoutOrder = i, Parent = arr })
		new("Frame", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(1, 0), Size = UDim2.new(0, 2, 1, 0), BackgroundColor3 = c, BorderSizePixel = 0, Parent = r })
		new("TextLabel", { BackgroundTransparency = 1, Position = UDim2.fromOffset(8, 0), Size = UDim2.new(1, -16, 1, 0), Text = e.name, Font = T.semi, TextSize = 14,
			TextColor3 = c, TextXAlignment = Enum.TextXAlignment.Right, Parent = r })
	end
end
function UI:SetArrayList(v) self.arrayOn = v; self:_refreshArray() end

-- WINDOW STATE -----------------------------------------------------------------------------------------------------------------
function UI:_closePopup()
	if self.openPopup then pcall(self.openPopup); self.openPopup = nil end
end

function UI:SetVisible(v)
	self.visible = v
	if not v then
		if self.openPicker then pcall(function() self.openPicker:Close() end) end
		self:_closePopup()
		self:_tip(nil)
	end
	self:_fade(v)
	if v then
		self.root.Visible = true
		Sfx.Play("open")
		tween(self.scale, .28, { Scale = self.baseScale }, Enum.EasingStyle.Quint)
	else
		pcall(function() self.searchBox:ReleaseFocus() end)
		Sfx.Play("close")
		tween(self.scale, .16, { Scale = self.baseScale * .97 })
		task.delay(.18, function() if not self.visible then self.root.Visible = false end end)
	end
end
function UI:Toggle() self:SetVisible(not self.visible) end

function UI:SetScale(s)
	self.baseScale = (self.autoScale or 1) * s
	self.root.Size = UDim2.fromScale(1 / self.baseScale, 1 / self.baseScale)
	tween(self.scale, .2, { Scale = self.baseScale })
	task.delay(.25, function() self:_layout() end)
end

function UI:SetBlur(size)
	self.blurSize = size
	if self.blur and self.visible then tween(self.blur, .3, { Size = size }) end
end

function UI:Destroy()
	pcall(function() if self.blur then self.blur:Destroy() end end)
	for _, c in ipairs(self.conns) do pcall(function() c:Disconnect() end) end
	self.gui:Destroy()
end

-- every saved setting: toggles, sliders, keybinds, colours, text boxes and choices
function UI:GetConfig()
	local out = {}
	for id, f in pairs(self.flags) do
		local ok, v = pcall(function() return f.obj:Get() end)
		if ok and v ~= nil then
			if f.kind == "key" then v = v and v.Name or ""
			elseif f.kind == "color" then v = colorHex(v) end
			out[id] = v
		end
	end
	return out
end

-- sliders and keybinds first, toggles last: a module reads its sliders when it turns on
function UI:ApplyConfig(cfg)
	for pass = 1, 2 do
		for id, f in pairs(self.flags) do
			local v = cfg[id]
			if v ~= nil and ((f.kind == "toggle") == (pass == 2)) then
				pcall(function()
					if f.kind == "key" then
						f.obj:Set(v ~= "" and Enum.KeyCode[v] or nil)
					elseif f.kind == "color" then
						local c = hexColor(v)
						if c and colorHex(f.obj:Get()) ~= colorHex(c) then f.obj:Set(c) end
					elseif f.obj:Get() ~= v then
						f.obj:Set(v)
					end
				end)
			end
		end
	end
end

-- THEME -----------------------------------------------------------------------------------------------------------------------
UI.Palette, UI.Remap, UI.PaletteMap = Theme.Palette, Theme.Remap, Theme.PaletteMap
-- applies a palette: every bound colour is recomputed; returns the colour map so the HUD can follow
function UI:ApplyPalette(P)
	local map = Theme.PaletteMap(Theme.cur, P)
	for _, k in ipairs(Theme.KEYS) do if P[k] then T[k] = P[k]; Theme.cur[k] = P[k] end end
	for _, b in ipairs(self.binds) do
		pcall(function() b[1][b[2]] = b[3]() end)
	end
	for _, t in ipairs(self.tabs) do pcall(t.refreshBadge) end
	self:_refreshArray()
	return map
end

UI.Theme = T
return UI
