-- UI window (v8 "Carbon"): a slim icon rail on the left (tooltips on hover, a sliding accent bar on the open tab), a header with a
-- breadcrumb, the big page title, search, fps / ping and close; the scrolling page; and a settings drawer that slides in from the
-- right for the module you open. Plus search, toasts (bottom right), the module list HUD, show / hide / scale / blur, config get /
-- apply and theme switching. Nothing here runs per frame.
local UIS = game:GetService("UserInputService")
local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")
local TextService = game:GetService("TextService")
local Stats = game:GetService("Stats")
local Logo = __import("core/logo")
local Icons = __import("core/icons")
local Sfx = __import("core/sfx")
local Theme = __import("ui/theme")
local B = __import("ui/base")
local T = B.T
local tween, new, corner, pad, bind, mkStroke, text, makeSwitch = B.tween, B.new, B.corner, B.pad, B.bind, B.mkStroke, B.text, B.makeSwitch
local WHITE, BLACK = B.WHITE, B.BLACK
local guiParent, colorHex, hexColor = B.guiParent, B.colorHex, B.hexColor

local W, H = 900, 600
local RAIL, HEAD_H, DRAWER_W = 64, 78, 360
local TAB_H = 40

local UI = {}
UI.__index = UI

function UI.new(opts)
	opts = opts or {}
	local self = setmetatable({
		tabs = {}, rows = {}, sections = {}, groups = {}, conns = {}, flags = {}, binds = {}, modules = {}, active = nil, visible = true,
		baseScale = 1, autoScale = 1, navOrder = 0, blurSize = 0, arrayOn = true, title = opts.Title or "Window",
	}, UI)

	local gui = new("ScreenGui", {
		Name = tostring(math.random(1e6, 9e6)), ResetOnSpawn = false, IgnoreGuiInset = true, ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = 999,
	})
	pcall(function() if syn and syn.protect_gui then syn.protect_gui(gui) end end)
	gui.Parent = guiParent()
	self.gui = gui

	local holder = new("Frame", { Name = "Root", Size = UDim2.fromOffset(W, H), AnchorPoint = Vector2.new(.5, .5), Position = UDim2.fromScale(.5, .5), BackgroundTransparency = 1, BorderSizePixel = 0, Parent = gui })
	-- one flat, offset shadow plate (cheap; no blurred glow)
	new("Frame", { AnchorPoint = Vector2.new(.5, .5), Position = UDim2.new(.5, 0, .5, 10), Size = UDim2.new(1, 20, 1, 20), BackgroundColor3 = BLACK, BackgroundTransparency = .72, BorderSizePixel = 0, ZIndex = 0, Parent = holder }, { corner(16) })
	local root = new("Frame", { Name = "Window", Size = UDim2.fromScale(1, 1), BorderSizePixel = 0, ClipsDescendants = true, Parent = holder }, { corner(10) })
	bind(self, root, "BackgroundColor3", "bg")
	mkStroke(self, "stroke", 0).Parent = root
	self.root = holder
	self.window = root

	pcall(function()
		local b = Instance.new("BlurEffect")
		b.Name = "ScrdsxGlass"; b.Size = 0; b.Parent = Lighting
		self.blur = b
	end)
	self.scale = new("UIScale", { Scale = .96, Parent = holder })
	do
		local cam = workspace.CurrentCamera
		local vh = cam and cam.ViewportSize.Y or 800
		self.autoScale = math.clamp(vh / 840, 0.85, 1.35)
		self.baseScale = self.autoScale
	end

	-- RAIL ---------------------------------------------------------------------------------------------------------------------
	local rail = new("Frame", { Size = UDim2.new(0, RAIL, 1, 0), BorderSizePixel = 0, Parent = root })
	bind(self, rail, "BackgroundColor3", "side")
	bind(self, new("Frame", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(1, 0), Size = UDim2.new(0, 1, 1, 0), BorderSizePixel = 0, Parent = rail }), "BackgroundColor3", "stroke")
	local brand = new("Frame", { Size = UDim2.new(1, 0, 0, 64), BackgroundTransparency = 1, Parent = rail })
	Logo.Make(brand, 30, UDim2.fromOffset((RAIL - 30) / 2, 18))
	bind(self, new("Frame", { Position = UDim2.fromOffset(18, 63), Size = UDim2.new(1, -36, 0, 1), BorderSizePixel = 0, Parent = rail }), "BackgroundColor3", "stroke")
	local nav = new("ScrollingFrame", {
		Position = UDim2.fromOffset(0, 72), Size = UDim2.new(1, 0, 1, -80), BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 0,
		AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new(), ScrollingDirection = Enum.ScrollingDirection.Y, Parent = rail,
	})
	local list = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, ZIndex = 2, Parent = nav })
	new("UIListLayout", { HorizontalAlignment = Enum.HorizontalAlignment.Center, Padding = UDim.new(0, 2), SortOrder = Enum.SortOrder.LayoutOrder, Parent = list })
	-- the accent bar on the rail's left edge that slides to the open tab
	local indicator = new("Frame", { Position = UDim2.fromOffset(0, 0), Size = UDim2.fromOffset(3, 18), BorderSizePixel = 0, ZIndex = 3, Parent = nav }, { corner(2) })
	bind(self, indicator, "BackgroundColor3", "accent")
	self.nav, self.navList, self.indicator = nav, list, indicator

	-- MAIN -----------------------------------------------------------------------------------------------------------------------
	local main = new("Frame", { Position = UDim2.fromOffset(RAIL, 0), Size = UDim2.new(1, -RAIL, 1, 0), BackgroundTransparency = 1, Parent = root })
	local head = new("Frame", { Size = UDim2.new(1, 0, 0, HEAD_H), BackgroundTransparency = 1, Parent = main })
	self.crumb = text(self, (opts.Title or "Window"):upper(), 10, "dim", T.bold); self.crumb.Position = UDim2.fromOffset(26, 19); self.crumb.Size = UDim2.fromOffset(300, 12); self.crumb.TextWrapped = false; self.crumb.Parent = head
	local titleRow = new("Frame", { Position = UDim2.fromOffset(26, 34), Size = UDim2.new(1, -420, 0, 28), BackgroundTransparency = 1, ClipsDescendants = true, Parent = head })
	new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, VerticalAlignment = Enum.VerticalAlignment.Center, Padding = UDim.new(0, 12), SortOrder = Enum.SortOrder.LayoutOrder, Parent = titleRow })
	self.pageTitle = text(self, "", 21, "text", T.title); self.pageTitle.Size = UDim2.fromOffset(0, 28); self.pageTitle.AutomaticSize = Enum.AutomaticSize.X; self.pageTitle.TextWrapped = false; self.pageTitle.LayoutOrder = 1; self.pageTitle.Parent = titleRow
	self.pageSub = text(self, "", 12, "dim", T.mono); self.pageSub.Size = UDim2.fromOffset(0, 28); self.pageSub.AutomaticSize = Enum.AutomaticSize.X; self.pageSub.TextWrapped = false; self.pageSub.LayoutOrder = 2; self.pageSub.Parent = titleRow
	self.pageSub.TextYAlignment = Enum.TextYAlignment.Center

	local bar = new("Frame", { AnchorPoint = Vector2.new(1, .5), Position = UDim2.new(1, -22, .5, 0), Size = UDim2.fromOffset(0, 32), AutomaticSize = Enum.AutomaticSize.X, BackgroundTransparency = 1, Parent = head })
	new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, HorizontalAlignment = Enum.HorizontalAlignment.Right, VerticalAlignment = Enum.VerticalAlignment.Center, Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder, Parent = bar })

	local sb = new("Frame", { Size = UDim2.fromOffset(200, 32), BorderSizePixel = 0, LayoutOrder = 1, Parent = bar }, { corner(7) })
	bind(self, sb, "BackgroundColor3", "panel")
	local sbStroke = mkStroke(self, "stroke", 0); sbStroke.Parent = sb
	local glass = text(self, "⌕", 15, "dim", T.bold, Enum.TextXAlignment.Center); glass.Position = UDim2.fromOffset(6, 0); glass.Size = UDim2.fromOffset(22, 32); glass.TextWrapped = false; glass.Parent = sb
	local box = new("TextBox", {
		BackgroundTransparency = 1, Size = UDim2.new(1, -60, 1, 0), Position = UDim2.fromOffset(30, 0), Text = "", PlaceholderText = "Search modules", ClearTextOnFocus = false,
		Font = T.font, TextSize = 13, TextXAlignment = Enum.TextXAlignment.Left, ClipsDescendants = true, Parent = sb,
	})
	bind(self, box, "TextColor3", "text"); bind(self, box, "PlaceholderColor3", "dim")
	local hint = new("Frame", { AnchorPoint = Vector2.new(1, .5), Position = UDim2.new(1, -7, .5, 0), Size = UDim2.fromOffset(18, 18), BorderSizePixel = 0, Parent = sb }, { corner(4) })
	bind(self, hint, "BackgroundColor3", "elem")
	local hintL = text(self, "/", 11, "dim", T.mono, Enum.TextXAlignment.Center); hintL.Size = UDim2.fromScale(1, 1); hintL.TextWrapped = false; hintL.Parent = hint
	self.searchBox = box
	box.Focused:Connect(function() tween(sbStroke, .15, { Color = T.strokeOn }); tween(glass, .15, { TextColor3 = T.accent }); hint.Visible = false end)
	box.FocusLost:Connect(function()
		tween(sbStroke, .15, { Color = T.stroke }); tween(glass, .15, { TextColor3 = T.dim })
		hint.Visible = box.Text == ""
	end)
	box:GetPropertyChangedSignal("Text"):Connect(function() self:_search(box.Text) end)

	-- fps / ping, once a second, only written while the window is open
	local stat = new("Frame", { Size = UDim2.fromOffset(0, 32), AutomaticSize = Enum.AutomaticSize.X, BorderSizePixel = 0, LayoutOrder = 2, Parent = bar }, { corner(7), pad(12, 12, 0, 0) })
	bind(self, stat, "BackgroundColor3", "panel")
	mkStroke(self, "stroke", 0).Parent = stat
	local dot = new("Frame", { AnchorPoint = Vector2.new(0, .5), Position = UDim2.new(0, 0, .5, 0), Size = UDim2.fromOffset(6, 6), BorderSizePixel = 0, BackgroundColor3 = Color3.fromRGB(150, 220, 120), Parent = stat }, { corner(2) })
	local statL = new("TextLabel", { BackgroundTransparency = 1, Position = UDim2.fromOffset(13, 0), Size = UDim2.fromOffset(0, 32), AutomaticSize = Enum.AutomaticSize.X, Text = "-- fps",
		Font = T.mono, TextSize = 12, Parent = stat })
	bind(self, statL, "TextColor3", "sub")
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
					statL.Text = ping and ("%d fps  %d ms"):format(fps, ping) or ("%d fps"):format(fps)
					dot.BackgroundColor3 = fps >= 50 and Color3.fromRGB(150, 220, 120) or (fps >= 30 and Color3.fromRGB(236, 190, 100) or Color3.fromRGB(232, 104, 92))
				end
			end
		end)
	end

	local close = new("TextButton", { Size = UDim2.fromOffset(32, 32), BorderSizePixel = 0, AutoButtonColor = false, Text = "", LayoutOrder = 3, Parent = bar }, { corner(7) })
	bind(self, close, "BackgroundColor3", "panel")
	local closeSt = mkStroke(self, "stroke", 0); closeSt.Parent = close
	local cx = text(self, "×", 18, "sub", T.bold, Enum.TextXAlignment.Center); cx.Size = UDim2.fromScale(1, 1); cx.TextWrapped = false; cx.Parent = close
	close.MouseEnter:Connect(function() tween(close, .12, { BackgroundColor3 = Color3.fromRGB(200, 70, 62) }); tween(cx, .12, { TextColor3 = WHITE }); tween(closeSt, .12, { Transparency = 1 }) end)
	close.MouseLeave:Connect(function() tween(close, .12, { BackgroundColor3 = T.panel }); tween(cx, .12, { TextColor3 = T.sub }); tween(closeSt, .12, { Transparency = 0 }) end)
	close.MouseButton1Click:Connect(function() Sfx.Play("click"); self:SetVisible(false) end)

	-- drag by the header (not its buttons) or the logo
	do
		local dragging, start, origin
		local function begin(i)
			if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
				local p, a, z = i.Position, bar.AbsolutePosition, bar.AbsoluteSize
				if p.X >= a.X and p.X <= a.X + z.X and p.Y >= a.Y and p.Y <= a.Y + z.Y then return end
				dragging, start, origin = true, i.Position, holder.Position
			end
		end
		head.InputBegan:Connect(begin)
		brand.InputBegan:Connect(begin)
		table.insert(self.conns, UIS.InputChanged:Connect(function(i)
			if dragging and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then
				local d = i.Position - start
				holder.Position = UDim2.new(origin.X.Scale, origin.X.Offset + d.X, origin.Y.Scale, origin.Y.Offset + d.Y)
			end
		end))
		table.insert(self.conns, UIS.InputEnded:Connect(function(i)
			if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then dragging = false end
		end))
	end

	-- PAGE ---------------------------------------------------------------------------------------------------------------------
	local content = new("ScrollingFrame", {
		Position = UDim2.fromOffset(0, HEAD_H), Size = UDim2.new(1, 0, 1, -HEAD_H), BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 3,
		AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new(), Parent = main,
	})
	bind(self, content, "ScrollBarImageColor3", "off")
	new("UIListLayout", { Padding = UDim.new(0, 10), SortOrder = Enum.SortOrder.LayoutOrder, Parent = content })
	pad(26, 26, 0, 24).Parent = content
	self.content = content
	self.panel = { mod = nil }

	-- SETTINGS DRAWER (slides in from the right over a dimmed page) ----------------------------------------------------------------
	local scrim = new("TextButton", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = BLACK, BackgroundTransparency = 1, AutoButtonColor = false, Text = "", Visible = false, ZIndex = 10, Parent = root })
	scrim.MouseButton1Click:Connect(function() self:_closeDrawer() end)
	local drawer = new("Frame", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, DRAWER_W + 8, 0, 0), Size = UDim2.new(0, DRAWER_W, 1, 0), BorderSizePixel = 0, ZIndex = 11, Parent = root })
	bind(self, drawer, "BackgroundColor3", "panel")
	bind(self, new("Frame", { Size = UDim2.new(0, 1, 1, 0), BorderSizePixel = 0, Parent = drawer }), "BackgroundColor3", "stroke")
	local dhead = new("Frame", { Size = UDim2.new(1, 0, 0, 70), BackgroundTransparency = 1, Parent = drawer })
	local dCrumb = text(self, "MODULE SETTINGS", 10, "dim", T.bold); dCrumb.Position = UDim2.fromOffset(22, 16); dCrumb.Size = UDim2.fromOffset(200, 12); dCrumb.TextWrapped = false; dCrumb.Parent = dhead
	self.drawerName = text(self, "", 17, "text", T.title); self.drawerName.Position = UDim2.fromOffset(22, 31); self.drawerName.Size = UDim2.new(1, -130, 0, 22); self.drawerName.TextWrapped = false; self.drawerName.TextTruncate = Enum.TextTruncate.AtEnd; self.drawerName.Parent = dhead
	self.drawerStat = text(self, "", 11, "dim", T.mono); self.drawerStat.Position = UDim2.fromOffset(22, 52); self.drawerStat.Size = UDim2.new(1, -130, 0, 12); self.drawerStat.TextWrapped = false; self.drawerStat.Parent = dhead
	local _, dSet = makeSwitch(self, dhead, Vector2.new(1, .5), UDim2.new(1, -58, .5, 0), function() return self.drawerMod ~= nil and self.drawerMod.get() end)
	self.drawerSet = dSet
	local dSwHit = new("TextButton", { AnchorPoint = Vector2.new(1, .5), Position = UDim2.new(1, -52, .5, 0), Size = UDim2.fromOffset(46, 36), BackgroundTransparency = 1, Text = "", Parent = dhead })
	dSwHit.MouseButton1Click:Connect(function() local m = self.drawerMod; if m then m.apply(not m.get()) end end)
	local dClose = new("TextButton", { AnchorPoint = Vector2.new(1, .5), Position = UDim2.new(1, -16, .5, 0), Size = UDim2.fromOffset(28, 28), BorderSizePixel = 0, AutoButtonColor = false, Text = "", Parent = dhead }, { corner(6) })
	bind(self, dClose, "BackgroundColor3", "elem")
	local dcx = text(self, "×", 16, "sub", T.bold, Enum.TextXAlignment.Center); dcx.Size = UDim2.fromScale(1, 1); dcx.TextWrapped = false; dcx.Parent = dClose
	dClose.MouseEnter:Connect(function() tween(dClose, .12, { BackgroundColor3 = T.hover }); tween(dcx, .12, { TextColor3 = T.text }) end)
	dClose.MouseLeave:Connect(function() tween(dClose, .12, { BackgroundColor3 = T.elem }); tween(dcx, .12, { TextColor3 = T.sub }) end)
	dClose.MouseButton1Click:Connect(function() Sfx.Play("click", .5); self:_closeDrawer() end)
	bind(self, new("Frame", { Position = UDim2.fromOffset(0, 70), Size = UDim2.new(1, 0, 0, 1), BorderSizePixel = 0, Parent = drawer }), "BackgroundColor3", "stroke")
	local dScroll = new("ScrollingFrame", {
		Position = UDim2.fromOffset(0, 71), Size = UDim2.new(1, 0, 1, -71), BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 3,
		AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new(), Parent = drawer,
	})
	bind(self, dScroll, "ScrollBarImageColor3", "off")
	new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Parent = dScroll })
	pad(10, 12, 8, 16).Parent = dScroll
	self.scrim, self.drawer, self.drawerScroll = scrim, drawer, dScroll

	-- tooltip for the rail
	local tip = new("Frame", { Size = UDim2.fromOffset(0, 26), AutomaticSize = Enum.AutomaticSize.X, BorderSizePixel = 0, Visible = false, ZIndex = 30, Parent = root }, { corner(6), pad(10, 10, 0, 0) })
	bind(self, tip, "BackgroundColor3", "elem")
	mkStroke(self, "off", 0).Parent = tip
	local tipL = text(self, "", 12, "text", T.semi); tipL.Size = UDim2.fromOffset(0, 26); tipL.AutomaticSize = Enum.AutomaticSize.X; tipL.TextWrapped = false; tipL.ZIndex = 31; tipL.Parent = tip
	self.tip, self.tipL = tip, tipL

	-- OVERLAY (dropdown lists, colour popups) ----------------------------------------------------------------------------
	self.overlay = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 50, Parent = gui })

	-- TOASTS (bottom right, newest at the bottom) + MODULE LIST (top right) ------------------------------------------------------
	self.toasts = new("Frame", { AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -18, 1, -18), Size = UDim2.fromOffset(320, 520), BackgroundTransparency = 1, Parent = gui })
	new("UIListLayout", { Padding = UDim.new(0, 8), HorizontalAlignment = Enum.HorizontalAlignment.Right, VerticalAlignment = Enum.VerticalAlignment.Bottom, SortOrder = Enum.SortOrder.LayoutOrder, Parent = self.toasts })
	self.toastN = 0
	self.array = new("Frame", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -14, 0, 14), Size = UDim2.fromOffset(300, 600), BackgroundTransparency = 1, Parent = gui })
	new("UIListLayout", { HorizontalAlignment = Enum.HorizontalAlignment.Right, SortOrder = Enum.SortOrder.LayoutOrder, Parent = self.array })

	tween(self.scale, .4, { Scale = self.baseScale }, Enum.EasingStyle.Quint)
	Sfx.Preload()
	task.delay(.1, function() Sfx.Play("open") end)
	if self.blur and self.blurSize > 0 then tween(self.blur, .4, { Size = self.blurSize }) end
	return self
end

-- TABS ----------------------------------------------------------------------------------------------------------------------
-- opts: { Icon = n, Section = "Combat" }. A tab is an icon square in the rail (a two-letter mark when the executor cannot load images),
-- a tooltip with its name on hover, and a small accent count when modules on it are on. A short line separates sections.
function UI:Tab(name, opts)
	opts = opts or {}
	local idx = #self.tabs + 1
	if opts.Section and opts.Section ~= self.lastNavSection then
		if self.lastNavSection then
			self.navOrder = self.navOrder + 1
			local gap = new("Frame", { Size = UDim2.fromOffset(RAIL, 13), BackgroundTransparency = 1, LayoutOrder = self.navOrder, Parent = self.navList })
			bind(self, new("Frame", { AnchorPoint = Vector2.new(.5, .5), Position = UDim2.fromScale(.5, .5), Size = UDim2.fromOffset(22, 1), BorderSizePixel = 0, Parent = gap }), "BackgroundColor3", "stroke")
		end
		self.lastNavSection = opts.Section
	end
	self.navOrder = self.navOrder + 1
	local tab
	local btn = new("TextButton", { Size = UDim2.fromOffset(42, TAB_H), BackgroundTransparency = 1, AutoButtonColor = false, Text = "", LayoutOrder = self.navOrder, BorderSizePixel = 0, ZIndex = 2, Parent = self.navList }, { corner(8) })
	bind(self, btn, "BackgroundColor3", "accentDim")
	local function onCol() return self.active == tab and T.accent or T.sub end
	local ico = opts.Icon and Icons.Make(btn, opts.Icon, 18, UDim2.fromScale(.5, .5))
	local mark
	if ico then
		ico.AnchorPoint = Vector2.new(.5, .5); ico.ZIndex = 3
		bind(self, ico, "ImageColor3", onCol)
	else
		mark = text(self, name:sub(1, 2), 13, "sub", T.bold, Enum.TextXAlignment.Center); mark.Size = UDim2.fromScale(1, 1); mark.TextWrapped = false; mark.ZIndex = 3; mark.Parent = btn
		bind(self, mark, "TextColor3", onCol)
	end
	local badge = new("Frame", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 1, 0, 3), Size = UDim2.fromOffset(0, 13), AutomaticSize = Enum.AutomaticSize.X, BorderSizePixel = 0, Visible = false, ZIndex = 4, Parent = btn }, { corner(4), pad(3, 3, 0, 0) })
	bind(self, badge, "BackgroundColor3", "accent")
	local badgeL = text(self, "", 9, "bg", T.bold, Enum.TextXAlignment.Center); badgeL.Size = UDim2.fromOffset(0, 13); badgeL.AutomaticSize = Enum.AutomaticSize.X; badgeL.TextWrapped = false; badgeL.ZIndex = 5; badgeL.Parent = badge
	new("UISizeConstraint", { MinSize = Vector2.new(7, 0), Parent = badgeL })

	local page = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, LayoutOrder = idx, Visible = false, Parent = self.content })
	new("UIListLayout", { Padding = UDim.new(0, 10), SortOrder = Enum.SortOrder.LayoutOrder, Parent = page })
	local header = text(self, name:upper(), 10, "dim", T.bold)
	header.Size = UDim2.new(1, 0, 0, 22); header.LayoutOrder = -1; header.Visible = false; header.TextWrapped = false; header.TextYAlignment = Enum.TextYAlignment.Bottom; header.Parent = page

	local icoEl = ico or mark
	local colProp = ico and "ImageColor3" or "TextColor3"
	tab = { name = name, btn = btn, ico = icoEl, colProp = colProp, badge = badge, page = page, header = header, win = self, index = idx, iconIdx = opts.Icon, section = opts.Section, modCount = 0, onCount = 0 }
	tab.refreshBadge = function()
		badge.Visible = tab.onCount > 0
		badgeL.Text = tostring(tab.onCount)
		if self.active == tab then self:_pageSub(tab) end
	end
	setmetatable(tab, { __index = UI.TabMethods })
	table.insert(self.tabs, tab)

	btn.MouseEnter:Connect(function()
		if self.active ~= tab then tween(icoEl, .12, { [colProp] = T.text }); tween(btn, .12, { BackgroundTransparency = .5 }) end
		self:_showTip(tab)
	end)
	btn.MouseLeave:Connect(function()
		if self.active ~= tab then tween(icoEl, .12, { [colProp] = T.sub }); tween(btn, .15, { BackgroundTransparency = 1 }) end
		if self.tipFor == tab then self.tip.Visible = false; self.tipFor = nil end
	end)
	btn.MouseButton1Click:Connect(function()
		if self.searchBox.Text ~= "" then self.searchBox.Text = "" end
		if self.active ~= tab then Sfx.Play("tab") end
		self:Select(tab)
	end)
	btn:GetPropertyChangedSignal("AbsolutePosition"):Connect(function() if self.active == tab then self:_moveIndicator(false) end end)
	if not self.active then self:Select(tab) end
	return tab
end

-- rail positions in the window's own (unscaled) pixels
function UI:_unscaled() local s = self.scale and self.scale.Scale or 1; return s > 0 and s or 1 end

function UI:_moveIndicator(animate)
	local tab = self.active
	if not tab then return end
	local s = self:_unscaled()
	local y = (tab.btn.AbsolutePosition.Y - self.navList.AbsolutePosition.Y) / s
	local goal = UDim2.fromOffset(0, y + (TAB_H - 18) / 2)
	if animate then tween(self.indicator, .3, { Position = goal }, Enum.EasingStyle.Quart) else self.indicator.Position = goal end
end

function UI:_showTip(tab)
	local s = self:_unscaled()
	local y = (tab.btn.AbsolutePosition.Y - self.window.AbsolutePosition.Y) / s + (TAB_H - 26) / 2
	self.tipL.Text = tab.name .. (tab.onCount > 0 and ("  ·  " .. tab.onCount .. " on") or "")
	self.tip.Position = UDim2.fromOffset(RAIL + 6, y)
	self.tip.Visible = true
	self.tipFor = tab
end

function UI:_pageSub(tab)
	local parts = {}
	if tab.modCount > 0 then parts[#parts + 1] = tab.modCount .. (tab.modCount == 1 and " module" or " modules") end
	if tab.onCount > 0 then parts[#parts + 1] = tab.onCount .. " on" end
	self.pageSub.Text = table.concat(parts, " · ")
end

function UI:Select(tab)
	local animate = self.active ~= nil
	self.active = tab
	self:_closePopup()
	self:_closeDrawer(true)
	for _, t in ipairs(self.tabs) do
		local on = t == tab
		tween(t.ico, .2, { [t.colProp] = on and T.accent or T.sub })
		tween(t.btn, .2, { BackgroundTransparency = on and 0 or 1 })
		if not on then t.page.Visible = false end
	end
	self:_moveIndicator(animate)
	self.crumb.Text = (self.title .. "  /  " .. (tab.section or tab.name)):upper()
	self.pageTitle.Text = tab.name
	self:_pageSub(tab)
	tab.page.Visible = true
	self.content.CanvasPosition = Vector2.zero
end

-- DRAWER ------------------------------------------------------------------------------------------------------------------------
-- m = { name, get(), apply(v), status(), inner (the frame with its settings), onClose() } (made by ui/module.lua)
function UI:_openDrawer(m)
	self:_closePopup()
	local prev = self.drawerMod
	if prev and prev ~= m then prev.inner.Visible = false; prev.onClose() end
	self.drawerMod = m
	m.inner.Visible = true
	self.drawerName.Text = m.name
	self:_drawerSync(false)
	self.drawerScroll.CanvasPosition = Vector2.zero
	if not self.drawerOpen then
		self.drawerOpen = true
		self.scrim.Visible = true
		tween(self.scrim, .25, { BackgroundTransparency = .55 })
		tween(self.drawer, .32, { Position = UDim2.new(1, 0, 0, 0) }, Enum.EasingStyle.Quart)
	end
end

function UI:_closeDrawer(instant)
	if not self.drawerOpen then return end
	self.drawerOpen = false
	self:_closePopup()
	if self.openPicker then pcall(function() self.openPicker:Close() end) end
	local m = self.drawerMod
	local function done()
		if self.drawerOpen then return end
		self.scrim.Visible = false
		if m and self.drawerMod == m then m.inner.Visible = false; m.onClose(); self.drawerMod = nil end
	end
	if instant then
		self.scrim.BackgroundTransparency = 1
		self.drawer.Position = UDim2.new(1, DRAWER_W + 8, 0, 0)
		done()
		return
	end
	tween(self.scrim, .2, { BackgroundTransparency = 1 })
	tween(self.drawer, .24, { Position = UDim2.new(1, DRAWER_W + 8, 0, 0) }, Enum.EasingStyle.Quart, Enum.EasingDirection.In)
	task.delay(.25, done)
end

function UI:_drawerSync(animate)
	local m = self.drawerMod
	if not m then return end
	self.drawerSet(m.get(), animate)
	self.drawerStat.Text = m.status()
end

-- v3 compatibility: "panels" are the module's settings drawer now
function UI:OpenPanel(mod) if mod and mod.setOpen then mod.setOpen(true) end end
function UI:ClosePanel() self:_closeDrawer() end

-- SEARCH ----------------------------------------------------------------------------------------------------------------------
function UI:_search(q)
	q = q:lower():gsub("^%s+", ""):gsub("%s+$", "")
	if q == "" then
		for _, t in ipairs(self.tabs) do t.header.Visible = false; t.page.Visible = t == self.active end
		for _, r in ipairs(self.rows) do r.frame.Visible = true end
		for _, g in ipairs(self.groups) do g.frame.Visible = #g.rows > 0 and not (g.sec and g.sec.collapsed) end
		if self.active then
			self.crumb.Text = (self.title .. "  /  " .. (self.active.section or self.active.name)):upper()
			self.pageTitle.Text = self.active.name; self:_pageSub(self.active)
		end
		return
	end
	self:_closePopup()
	self:_closeDrawer(true)
	local hits, n = {}, 0
	for _, r in ipairs(self.rows) do
		if r.keep then
			r.frame.Visible = true
		else
			local m = r.name:find(q, 1, true) ~= nil or r.tab.name:lower():find(q, 1, true) ~= nil
			r.frame.Visible = m
			if m then hits[r.tab] = true; n = n + 1 end
		end
	end
	for _, g in ipairs(self.groups) do
		local any = false
		for _, f in ipairs(g.rows) do if f.Visible then any = true; break end end
		g.frame.Visible = any
	end
	for _, t in ipairs(self.tabs) do
		local has = hits[t] == true
		t.header.Visible = has
		t.page.Visible = has
	end
	self.crumb.Text = (self.title .. "  /  SEARCH"):upper()
	self.pageTitle.Text = "\"" .. q .. "\""
	self.pageSub.Text = n .. (n == 1 and " result" or " results")
	self.content.CanvasPosition = Vector2.zero
end

-- TOASTS ----------------------------------------------------------------------------------------------------------------------
local KINDS = {
	info = { color = nil, sound = "notify", title = "Notice" },
	success = { color = Color3.fromRGB(150, 220, 120), sound = "success", title = "Done" },
	warn = { color = Color3.fromRGB(240, 120, 96), sound = "warn", title = "Heads up" },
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

-- a squared card at the bottom right: a coloured stripe on the left, a small title, the message (wraps), a timer line along the
-- bottom. Slides in from the right, fades out.
function UI:Notify(str, seconds, kind)
	str = tostring(str)
	kind = KINDS[kind or ""] and kind or guessKind(str)
	local K = KINDS[kind]
	local col = K.color or T.accent
	seconds = seconds or 3
	Sfx.Play(K.sound, .7)
	self.toastN = (self.toastN or 0) + 1
	local slot = new("Frame", { Size = UDim2.fromOffset(300, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, LayoutOrder = self.toastN, Parent = self.toasts })
	-- toasts are short-lived: plain colours, no theme binds (binds would pile up for every toast ever shown)
	local card = new("CanvasGroup", { Position = UDim2.fromOffset(24, 0), Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundColor3 = T.panel, BorderSizePixel = 0, GroupTransparency = 1, Parent = slot }, { corner(8) })
	new("UIStroke", { Color = T.stroke, Thickness = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Parent = card })
	new("Frame", { Size = UDim2.new(0, 3, 1, 0), BackgroundColor3 = col, BorderSizePixel = 0, Parent = card })
	local body = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, Parent = card }, { pad(16, 14, 10, 12) })
	new("UIListLayout", { Padding = UDim.new(0, 2), SortOrder = Enum.SortOrder.LayoutOrder, Parent = body })
	new("TextLabel", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 13), Text = K.title:upper(), Font = T.bold, TextSize = 10, TextColor3 = col, TextXAlignment = Enum.TextXAlignment.Left, LayoutOrder = 1, Parent = body })
	local l = new("TextLabel", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Text = str, Font = T.font, TextSize = 13, TextColor3 = T.text,
		TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Left, LayoutOrder = 2, Parent = body })
	local bar = new("Frame", { AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 3, 1, 0), Size = UDim2.new(1, -3, 0, 2), BackgroundColor3 = col, BackgroundTransparency = .5, BorderSizePixel = 0, Parent = card })
	tween(card, .3, { Position = UDim2.fromOffset(0, 0), GroupTransparency = 0 }, Enum.EasingStyle.Quart)
	tween(bar, seconds, { Size = UDim2.new(0, 0, 0, 2) }, Enum.EasingStyle.Linear)
	task.delay(seconds, function()
		if not slot.Parent then return end
		tween(card, .22, { Position = UDim2.fromOffset(18, 0), GroupTransparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		task.wait(.24)
		pcall(function() slot:Destroy() end)
	end)
	return l
end

-- MODULE LIST (HUD) -----------------------------------------------------------------------------------------------------------
-- one small panel at the top right: the name, a count, then every module that is on (A-Z) with an accent square.
-- Rebuilt only when a module changes (never per frame).
function UI:_refreshArray()
	local arr = self.array
	if not arr then return end
	for _, c in ipairs(arr:GetChildren()) do if c:IsA("Frame") then c:Destroy() end end
	if not self.arrayOn then return end
	local names = {}
	for _, m in ipairs(self.modules) do
		if m.get() and not m.hidden then names[#names + 1] = m.name end
	end
	if #names == 0 then return end
	table.sort(names, function(a, b) return a:lower() < b:lower() end)
	local panel = new("Frame", { Size = UDim2.fromOffset(0, 0), AutomaticSize = Enum.AutomaticSize.XY, BackgroundColor3 = T.bg, BackgroundTransparency = .12, BorderSizePixel = 0, Parent = arr }, { corner(8), pad(12, 14, 9, 10) })
	new("UIStroke", { Color = T.stroke, Thickness = 1, Parent = panel })
	new("UISizeConstraint", { MinSize = Vector2.new(130, 0), Parent = panel })
	new("UIListLayout", { Padding = UDim.new(0, 3), SortOrder = Enum.SortOrder.LayoutOrder, Parent = panel })
	local head = new("Frame", { Size = UDim2.new(1, 0, 0, 16), BackgroundTransparency = 1, LayoutOrder = 0, Parent = panel })
	new("TextLabel", { BackgroundTransparency = 1, Size = UDim2.new(0, 80, 1, 0), Text = self.title:upper(), Font = T.bold, TextSize = 10, TextColor3 = T.dim, TextXAlignment = Enum.TextXAlignment.Left, Parent = head })
	new("TextLabel", { BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(1, 0), Size = UDim2.new(0, 40, 1, 0), Text = tostring(#names), Font = T.mono, TextSize = 11, TextColor3 = T.accent, TextXAlignment = Enum.TextXAlignment.Right, Parent = head })
	for i, nm in ipairs(names) do
		local r = new("Frame", { Size = UDim2.fromOffset(0, 18), AutomaticSize = Enum.AutomaticSize.X, BackgroundTransparency = 1, LayoutOrder = i, Parent = panel })
		new("Frame", { AnchorPoint = Vector2.new(0, .5), Position = UDim2.new(0, 0, .5, 0), Size = UDim2.fromOffset(5, 5), BackgroundColor3 = T.accent, BorderSizePixel = 0, Parent = r }, { corner(1) })
		new("TextLabel", { BackgroundTransparency = 1, Position = UDim2.fromOffset(13, 0), Size = UDim2.fromOffset(0, 18), AutomaticSize = Enum.AutomaticSize.X, Text = nm, Font = T.semi, TextSize = 13,
			TextColor3 = T.text, TextXAlignment = Enum.TextXAlignment.Left, Parent = r })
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
		self.tip.Visible = false
	end
	if v then
		self.root.Visible = true
		Sfx.Play("open")
		if self.blur and self.blurSize > 0 then tween(self.blur, .3, { Size = self.blurSize }) end
		tween(self.scale, .28, { Scale = self.baseScale }, Enum.EasingStyle.Quint)
	else
		pcall(function() self.searchBox:ReleaseFocus() end)
		Sfx.Play("close")
		if self.blur then tween(self.blur, .2, { Size = 0 }) end
		tween(self.scale, .16, { Scale = self.baseScale * .96 })
		task.delay(.18, function() if not self.visible then self.root.Visible = false end end)
	end
end
function UI:Toggle() self:SetVisible(not self.visible) end

function UI:SetScale(s)
	self.baseScale = (self.autoScale or 1) * s
	tween(self.scale, .2, { Scale = self.baseScale })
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
	self:_refreshArray()
	return map
end

UI.Theme = T
return UI
