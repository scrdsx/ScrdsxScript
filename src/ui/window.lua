-- UI window (Feyzi v1.1, dashboard): one big rounded window centred over a dimmed (optionally blurred) game.
--   header   logo + name + version | "N active" pill, search, round close. Drag the header to move the window.
--   sidebar  the tabs grouped by section (COMBAT / GAME / CLIENT), icon + name + count; your Roblox profile at the bottom.
--   content  the selected tab: title + count, module cards in a grid (as many columns as fit), page settings as cards.
--   pane     a module's settings slide in on the right (icon tile, name, "Tab • N settings", description, Enabled, settings).
-- Plus search, toasts (bottom right), the module list (top right), show / hide / scale / blur, config get / apply and theme switching.
-- Nothing here runs per frame.
local UIS = game:GetService("UserInputService")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local TextService = game:GetService("TextService")
local HttpService = game:GetService("HttpService")
local Logo = __import("core/logo")
local Icons = __import("core/icons")
local Sfx = __import("core/sfx")
local Log = __import("core/log")
local Theme = __import("ui/theme")
local B = __import("ui/base")
local T = B.T
local tween, new, corner, pad, bind, text, makeSwitch = B.tween, B.new, B.corner, B.pad, B.bind, B.text, B.makeSwitch
local WHITE, BLACK = B.WHITE, B.BLACK
local guiParent, colorHex, hexColor = B.guiParent, B.colorHex, B.hexColor

local W_MAX, H_MAX = 960, 620  -- window size cap (unscaled px)
local HEADER_H, SIDE_W = 56, 206
local PAD, GAP = 18, 12        -- content padding, gap between cards
local CARD_H, MIN_CARD = 96, 212
local PANE_W = 318
local LAYOUT_FILE = "ScrdsxScript/feyzi_dash.json"

local UI = {}
UI.__index = UI

local function readLayout()
	local ok, d = pcall(function()
		if isfile and readfile and isfile(LAYOUT_FILE) then return HttpService:JSONDecode(readfile(LAYOUT_FILE)) end
	end)
	return (ok and type(d) == "table") and d or {}
end

-- a hairline: white at a low alpha, so it reads on any background colour
local function hair(parent, props)
	local f = new("Frame", { BackgroundColor3 = WHITE, BackgroundTransparency = .914, BorderSizePixel = 0 })
	for k, v in pairs(props) do f[k] = v end
	f.Parent = parent
	return f
end

-- a round button with a drawn cross (two thin rotated bars, no font glyph)
local function closeButton(parent, size, props)
	local b = new("TextButton", { Size = UDim2.fromOffset(size, size), BackgroundColor3 = WHITE, BackgroundTransparency = .95, BorderSizePixel = 0, AutoButtonColor = false, Text = "" }, { corner(size) })
	for k, v in pairs(props) do b[k] = v end
	local bars = {}
	for i, rot in ipairs({ 45, -45 }) do
		bars[i] = new("Frame", { AnchorPoint = Vector2.new(.5, .5), Position = UDim2.fromScale(.5, .5), Size = UDim2.fromOffset(math.floor(size * .42), 1.5), Rotation = rot, BackgroundColor3 = T.sub, BorderSizePixel = 0, Parent = b })
	end
	b.MouseEnter:Connect(function() tween(b, .12, { BackgroundTransparency = .88 }); for _, x in ipairs(bars) do tween(x, .12, { BackgroundColor3 = T.text }) end end)
	b.MouseLeave:Connect(function() tween(b, .15, { BackgroundTransparency = .95 }); for _, x in ipairs(bars) do tween(x, .15, { BackgroundColor3 = T.sub }) end end)
	b.Parent = parent
	return b
end

function UI.new(opts)
	opts = opts or {}
	local self = setmetatable({
		tabs = {}, rows = {}, sections = {}, conns = {}, flags = {}, binds = {}, modules = {}, grids = {}, visible = true, moduleToasts = true,
		baseScale = 1, autoScale = 1, blurSize = 0, arrayOn = true, title = opts.Title or "Window", layout = readLayout(),
		sideSections = {}, sideCount = 0,
	}, UI)

	local gui = new("ScreenGui", {
		Name = tostring(math.random(1e6, 9e6)), ResetOnSpawn = false, IgnoreGuiInset = true, ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = 999,
	})
	pcall(function() if syn and syn.protect_gui then syn.protect_gui(gui) end end)
	gui.Parent = guiParent()
	self.gui = gui

	self.dimmer = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = BLACK, BackgroundTransparency = 1, BorderSizePixel = 0, Parent = gui })
	local holder = new("Frame", { Name = "Root", AnchorPoint = Vector2.new(.5, .5), Position = UDim2.fromScale(.5, .5), Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Parent = gui })
	self.root = holder
	pcall(function()
		local b = Instance.new("BlurEffect")
		b.Name = "FeyziBlur"; b.Size = 0; b.Parent = Lighting
		self.blur = b
	end)
	self.scale = new("UIScale", { Scale = .96, Parent = holder })
	do
		local cam = workspace.CurrentCamera
		local vh = cam and cam.ViewportSize.Y or 800
		self.autoScale = math.clamp(vh / 900, 0.8, 1.25)
		self.baseScale = self.autoScale
	end
	-- the holder is sized 1/scale so that, once scaled, it covers the screen exactly (offsets inside are unscaled pixels)
	holder.Size = UDim2.fromScale(1 / self.baseScale, 1 / self.baseScale)

	-- WINDOW ------------------------------------------------------------------------------------------------------------------
	local lx, ly = tonumber(self.layout.x) or 0, tonumber(self.layout.y) or 0
	local win = new("Frame", { AnchorPoint = Vector2.new(.5, .5), Position = UDim2.new(.5, lx, .5, ly), Size = UDim2.fromOffset(W_MAX, H_MAX), BackgroundColor3 = WHITE, BorderSizePixel = 0, Parent = holder }, { corner(18) })
	local wg = new("UIGradient", { Rotation = 90, Parent = win })
	bind(self, wg, "Color", function() return ColorSequence.new(T.side, T.bg) end)
	new("UIStroke", { Color = WHITE, Transparency = .86, Thickness = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Parent = win })
	self.window = win

	-- HEADER ------------------------------------------------------------------------------------------------------------------
	local header = new("Frame", { Size = UDim2.new(1, 0, 0, HEADER_H), BackgroundTransparency = 1, Parent = win })
	local brand = new("Frame", { Position = UDim2.fromOffset(20, 0), Size = UDim2.fromOffset(0, HEADER_H), AutomaticSize = Enum.AutomaticSize.X, BackgroundTransparency = 1, Parent = header })
	new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, VerticalAlignment = Enum.VerticalAlignment.Center, Padding = UDim.new(0, 10), SortOrder = Enum.SortOrder.LayoutOrder, Parent = brand })
	local lg = Logo.Make(brand, 24); lg.LayoutOrder = 1
	bind(self, lg, lg:IsA("ImageLabel") and "ImageColor3" or "TextColor3", "gradB")
	local word = text(self, self.title, 17, "text", T.black); word.Size = UDim2.fromOffset(0, HEADER_H); word.AutomaticSize = Enum.AutomaticSize.X; word.TextWrapped = false; word.LayoutOrder = 2; word.Parent = brand
	local ver = text(self, opts.Version or "", 11, "dim", T.semi); ver.Size = UDim2.fromOffset(0, HEADER_H); ver.AutomaticSize = Enum.AutomaticSize.X; ver.TextWrapped = false; ver.LayoutOrder = 3; ver.Parent = brand

	local right = new("Frame", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -16, 0, 0), Size = UDim2.fromOffset(0, HEADER_H), AutomaticSize = Enum.AutomaticSize.X, BackgroundTransparency = 1, Parent = header })
	new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, HorizontalAlignment = Enum.HorizontalAlignment.Right, VerticalAlignment = Enum.VerticalAlignment.Center, Padding = UDim.new(0, 12), SortOrder = Enum.SortOrder.LayoutOrder, Parent = right })
	-- "N active"
	local pill = new("Frame", { Size = UDim2.fromOffset(0, 22), AutomaticSize = Enum.AutomaticSize.X, BackgroundColor3 = WHITE, BackgroundTransparency = .935, BorderSizePixel = 0, LayoutOrder = 1, Parent = right }, { corner(11), pad(10, 10, 0, 0) })
	local pillL = text(self, "0 active", 12, "sub"); pillL.Size = UDim2.fromOffset(0, 22); pillL.AutomaticSize = Enum.AutomaticSize.X; pillL.TextWrapped = false; pillL.Parent = pill
	self.activeL = pillL
	-- search: a capsule with a drawn magnifier, grows a little while focused
	local sb = new("Frame", { Size = UDim2.fromOffset(236, 30), BackgroundColor3 = WHITE, BackgroundTransparency = .95, BorderSizePixel = 0, LayoutOrder = 2, Parent = right }, { corner(15) })
	local sbStroke = new("UIStroke", { Color = WHITE, Transparency = .92, Thickness = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Parent = sb })
	local ring = new("Frame", { AnchorPoint = Vector2.new(.5, .5), Position = UDim2.new(0, 16, .5, -1), Size = UDim2.fromOffset(9, 9), BackgroundTransparency = 1, Parent = sb }, { corner(9) })
	local ringS = new("UIStroke", { Thickness = 1.4, Color = T.sub, Parent = ring })
	local handle = new("Frame", { AnchorPoint = Vector2.new(.5, .5), Position = UDim2.new(0, 21, .5, 4), Size = UDim2.fromOffset(4.5, 1.5), Rotation = 45, BackgroundColor3 = T.sub, BorderSizePixel = 0, Parent = sb })
	local box = new("TextBox", {
		BackgroundTransparency = 1, Size = UDim2.new(1, -44, 1, 0), Position = UDim2.fromOffset(32, 0), Text = "", PlaceholderText = "Search modules...", ClearTextOnFocus = false,
		Font = T.font, TextSize = 13, TextXAlignment = Enum.TextXAlignment.Left, ClipsDescendants = true, Parent = sb,
	})
	bind(self, box, "TextColor3", "text"); bind(self, box, "PlaceholderColor3", "dim")
	self.searchBox = box
	box.Focused:Connect(function()
		tween(sb, .2, { Size = UDim2.fromOffset(266, 30) }); tween(sbStroke, .15, { Color = T.accent, Transparency = .3 })
		tween(ringS, .15, { Color = T.text }); tween(handle, .15, { BackgroundColor3 = T.text })
	end)
	box.FocusLost:Connect(function()
		tween(sb, .2, { Size = UDim2.fromOffset(236, 30) }); tween(sbStroke, .15, { Color = WHITE, Transparency = .92 })
		tween(ringS, .15, { Color = T.sub }); tween(handle, .15, { BackgroundColor3 = T.sub })
	end)
	box:GetPropertyChangedSignal("Text"):Connect(function() self:_search(box.Text) end)
	local cb = closeButton(right, 28, { LayoutOrder = 3 })
	cb.MouseButton1Click:Connect(function() Sfx.Play("click"); self:SetVisible(false) end)

	hair(win, { Position = UDim2.fromOffset(16, HEADER_H), Size = UDim2.new(1, -32, 0, 1) })

	-- header drag moves the window (saved)
	header.InputBegan:Connect(function(i)
		if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
			self:_closePopup()
			self.drag = { start = i.Position, ox = win.Position.X.Offset, oy = win.Position.Y.Offset, moved = false }
		end
	end)
	table.insert(self.conns, UIS.InputChanged:Connect(function(i)
		local d = self.drag
		if d and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then
			local s = self:_s()
			local dx, dy = (i.Position.X - d.start.X) / s, (i.Position.Y - d.start.Y) / s
			if math.abs(dx) + math.abs(dy) > 3 then d.moved = true end
			if d.moved then win.Position = UDim2.new(.5, d.ox + dx, .5, d.oy + dy) end
		end
	end))
	table.insert(self.conns, UIS.InputEnded:Connect(function(i)
		local d = self.drag
		if d and (i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch) then
			self.drag = nil
			if d.moved then self:_saveLayout() end
		end
	end))

	-- SIDEBAR -----------------------------------------------------------------------------------------------------------------
	local side = new("Frame", { Position = UDim2.fromOffset(0, HEADER_H + 1), Size = UDim2.new(0, SIDE_W, 1, -(HEADER_H + 1)), BackgroundTransparency = 1, Parent = win })
	local sideScroll = new("ScrollingFrame", { Size = UDim2.new(1, 0, 1, -66), BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 0,
		AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new(), ScrollingDirection = Enum.ScrollingDirection.Y, Parent = side }, { pad(12, 12, 6, 8) })
	new("UIListLayout", { Padding = UDim.new(0, 2), SortOrder = Enum.SortOrder.LayoutOrder, Parent = sideScroll })
	self.sideScroll = sideScroll
	hair(win, { Position = UDim2.fromOffset(SIDE_W, HEADER_H + 8), Size = UDim2.new(0, 1, 1, -(HEADER_H + 20)) })
	-- profile corner: your avatar, display name and @name
	local prof = new("Frame", { AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 12, 1, -12), Size = UDim2.new(1, -24, 0, 46), BackgroundColor3 = WHITE, BackgroundTransparency = .965, BorderSizePixel = 0, Parent = side }, { corner(12) })
	new("UIStroke", { Color = WHITE, Transparency = .94, Thickness = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Parent = prof })
	local av = new("ImageLabel", { AnchorPoint = Vector2.new(0, .5), Position = UDim2.new(0, 9, .5, 0), Size = UDim2.fromOffset(28, 28), BackgroundColor3 = WHITE, BackgroundTransparency = .92, BorderSizePixel = 0, Image = "", Parent = prof }, { corner(14) })
	local lp = Players.LocalPlayer
	local pn = text(self, lp and lp.DisplayName or "Player", 13, "text", T.semi); pn.Position = UDim2.fromOffset(46, 7); pn.Size = UDim2.new(1, -54, 0, 17); pn.TextWrapped = false; pn.TextTruncate = Enum.TextTruncate.AtEnd; pn.Parent = prof
	local pu = text(self, "@" .. (lp and lp.Name or "?"), 11, "dim"); pu.Position = UDim2.fromOffset(46, 24); pu.Size = UDim2.new(1, -54, 0, 14); pu.TextWrapped = false; pu.TextTruncate = Enum.TextTruncate.AtEnd; pu.Parent = prof
	task.spawn(function()
		pcall(function() av.Image = Players:GetUserThumbnailAsync(lp.UserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size100x100) end)
	end)

	-- CONTENT -----------------------------------------------------------------------------------------------------------------
	self.content = new("Frame", { Position = UDim2.fromOffset(SIDE_W + 1, HEADER_H + 1), Size = UDim2.new(1, -(SIDE_W + 1), 1, -(HEADER_H + 1)), BackgroundTransparency = 1, ClipsDescendants = true, Parent = win })

	-- SETTINGS PANE -----------------------------------------------------------------------------------------------------------
	self:_buildPane()

	-- OVERLAY (dropdown lists, colour popups) -----------------------------------------------------------------------------------
	self.overlay = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 50, Parent = gui })
	self.panel = { mod = nil }
	-- tooltip (kept for old callers)
	local tip = new("Frame", { AnchorPoint = Vector2.new(.5, 0), Size = UDim2.fromOffset(0, 24), AutomaticSize = Enum.AutomaticSize.X, BackgroundColor3 = Color3.fromRGB(12, 14, 18), BorderSizePixel = 0, Visible = false, ZIndex = 40, Parent = gui }, { corner(9), pad(10, 10, 0, 0) })
	local tipL = text(self, "", 12, "text"); tipL.Size = UDim2.fromOffset(0, 24); tipL.AutomaticSize = Enum.AutomaticSize.X; tipL.TextWrapped = false; tipL.ZIndex = 41; tipL.Parent = tip
	self.tipF, self.tipL = tip, tipL

	-- TOASTS (bottom right, newest at the bottom) + MODULE LIST (top right) -------------------------------------------------------
	self.toasts = new("Frame", { AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -20, 1, -20), Size = UDim2.fromOffset(380, 520), BackgroundTransparency = 1, Parent = gui })
	new("UIListLayout", { Padding = UDim.new(0, 8), HorizontalAlignment = Enum.HorizontalAlignment.Right, VerticalAlignment = Enum.VerticalAlignment.Bottom, SortOrder = Enum.SortOrder.LayoutOrder, Parent = self.toasts })
	self.toastN = 0
	self.array = new("Frame", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -12, 0, 12), Size = UDim2.fromOffset(320, 700), BackgroundTransparency = 1, Parent = gui })
	new("UIListLayout", { Padding = UDim.new(0, 3), HorizontalAlignment = Enum.HorizontalAlignment.Right, SortOrder = Enum.SortOrder.LayoutOrder, Parent = self.array })

	pcall(function()
		table.insert(self.conns, gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(function() self:_fit() end))
	end)
	self:_fit()
	self:_fade(true)
	tween(self.scale, .4, { Scale = self.baseScale }, Enum.EasingStyle.Quint)
	Sfx.Preload()
	task.delay(.1, function() Sfx.Play("open") end)
	return self
end

function UI:_s() local s = self.scale and self.scale.Scale or 1; return s > 0 and s or 1 end

-- the window fits the screen: capped at W_MAX x H_MAX, never closer than 24 px to an edge
function UI:_fit()
	local s = self.baseScale > 0 and self.baseScale or 1
	local vs = self.gui.AbsoluteSize
	local vw, vh = vs.X / s, vs.Y / s
	if vw < 10 then return end
	self.window.Size = UDim2.fromOffset(math.floor(math.clamp(vw - 48, 560, W_MAX)), math.floor(math.clamp(vh - 48, 380, H_MAX)))
	task.defer(function() self:_regrid() end)
end

function UI:_tip(btn, str)
	if not btn then self.tipF.Visible = false; return end
	self.tipL.Text = str
	local a, z = btn.AbsolutePosition, btn.AbsoluteSize
	self.tipF.Position = UDim2.fromOffset(a.X + z.X / 2, a.Y + z.Y + 8)
	self.tipF.Visible = true
end

function UI:_fade(open)
	tween(self.dimmer, open and .3 or .2, { BackgroundTransparency = open and .5 or 1 })
	if self.blur then tween(self.blur, .3, { Size = open and self.blurSize or 0 }) end
end

function UI:_saveLayout()
	local out = { x = self.window.Position.X.Offset, y = self.window.Position.Y.Offset, tab = self.current and self.current.name or nil }
	self.layout = out
	pcall(function()
		if writefile then
			pcall(function() if makefolder then makefolder("ScrdsxScript") end end)
			writefile(LAYOUT_FILE, HttpService:JSONEncode(out))
		end
	end)
end

-- SIDEBAR ROWS + PAGES ------------------------------------------------------------------------------------------------------
local function sectionHeader(self, name)
	local sec = self.sideSections[name]
	if sec then return sec end
	self.sideCount = self.sideCount + 1
	sec = { order = self.sideCount * 1000 }
	self.sideSections[name] = sec
	local f = new("Frame", { Size = UDim2.new(1, 0, 0, self.sideCount == 1 and 24 or 34), BackgroundTransparency = 1, LayoutOrder = sec.order, Parent = self.sideScroll })
	local l = text(self, name:upper(), 10, "dim", T.bold); l.AnchorPoint = Vector2.new(0, 1); l.Position = UDim2.new(0, 10, 1, -6); l.Size = UDim2.new(1, -20, 0, 12); l.TextWrapped = false; l.Parent = f
	return sec
end

-- opts: { Icon = n, Section = "Combat" }. A sidebar row + a page in the content area.
function UI:Tab(name, opts)
	opts = opts or {}
	local idx = #self.tabs + 1
	local sec = sectionHeader(self, opts.Section or "Modules")
	local tab

	-- sidebar row: icon, name, count; the current row is filled with a short accent bar on its left
	local rowB = new("TextButton", { Size = UDim2.new(1, 0, 0, 34), BackgroundColor3 = WHITE, BackgroundTransparency = 1, BorderSizePixel = 0, AutoButtonColor = false, Text = "", LayoutOrder = sec.order + idx, Parent = self.sideScroll }, { corner(10) })
	local inner = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Parent = rowB })
	local ico = opts.Icon and Icons.Make(inner, opts.Icon, 16, UDim2.new(0, 12, .5, 0))
	if ico then ico.AnchorPoint = Vector2.new(0, .5); ico.ImageColor3 = T.sub end
	local nameL = text(self, name, 13, "sub", T.semi); nameL.Position = UDim2.fromOffset(ico and 38 or 14, 0); nameL.Size = UDim2.new(1, -80, 1, 0); nameL.TextWrapped = false; nameL.TextTruncate = Enum.TextTruncate.AtEnd; nameL.Parent = inner
	local countL = text(self, "", 11, "dim", T.semi, Enum.TextXAlignment.Right); countL.AnchorPoint = Vector2.new(1, 0); countL.Position = UDim2.new(1, -12, 0, 0); countL.Size = UDim2.fromOffset(40, 34); countL.TextWrapped = false; countL.Parent = inner
	local bar = new("Frame", { AnchorPoint = Vector2.new(0, .5), Position = UDim2.new(0, 0, .5, 0), Size = UDim2.fromOffset(3, 0), BorderSizePixel = 0, Parent = rowB }, { corner(2) })
	bind(self, bar, "BackgroundColor3", "accent")

	-- page: title + count, then a scrolling list (module grids and setting cards)
	local view = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Visible = false, Parent = self.content })
	local title = text(self, name, 16, "text", T.bold); title.Position = UDim2.fromOffset(PAD + 2, 14); title.Size = UDim2.new(1, -160, 0, 22); title.TextWrapped = false; title.Parent = view
	local titleCount = text(self, "", 12, "dim", T.font, Enum.TextXAlignment.Right); titleCount.AnchorPoint = Vector2.new(1, 0); titleCount.Position = UDim2.new(1, -PAD - 2, 0, 14); titleCount.Size = UDim2.fromOffset(160, 22); titleCount.TextWrapped = false; titleCount.Parent = view
	local body = new("ScrollingFrame", {
		Position = UDim2.fromOffset(0, 48), Size = UDim2.new(1, 0, 1, -48), BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 3,
		AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new(), ScrollingDirection = Enum.ScrollingDirection.Y, Parent = view,
	})
	bind(self, body, "ScrollBarImageColor3", "off")
	local page = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, Parent = body }, { pad(PAD, PAD, 0, PAD) })
	new("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder, Parent = page })

	tab = { name = name, frame = view, view = view, head = rowB, page = page, body = body, header = title, win = self, index = idx, section = opts.Section, icon = opts.Icon,
		modCount = 0, onCount = 0, folded = false, rowB = rowB, rowInner = inner, rowName = nameL, rowIcon = ico, rowBar = bar }
	tab.refreshBadge = function()
		countL.Text = tab.modCount > 0 and (tab.onCount > 0 and (tab.onCount .. "/" .. tab.modCount) or tostring(tab.modCount)) or ""
		titleCount.Text = tab.modCount > 0 and (("%d modules  ·  %d on"):format(tab.modCount, tab.onCount)) or ""
		self:_refreshActive()
	end
	tab.resize = function() end
	setmetatable(tab, { __index = UI.TabMethods })
	table.insert(self.tabs, tab)

	rowB.MouseButton1Click:Connect(function() if self.current ~= tab then Sfx.Play("tab", .6); self:Select(tab) end end)
	rowB.MouseEnter:Connect(function()
		if self.current == tab then return end
		tween(rowB, .12, { BackgroundTransparency = .965 }); tween(inner, .15, { Position = UDim2.fromOffset(2.5, 0) }); tween(nameL, .12, { TextColor3 = T.text })
	end)
	rowB.MouseLeave:Connect(function()
		if self.current == tab then return end
		tween(rowB, .15, { BackgroundTransparency = 1 }); tween(inner, .15, { Position = UDim2.fromOffset(0, 0) }); tween(nameL, .15, { TextColor3 = T.sub })
	end)

	if not self.current or self.layout.tab == name then self:Select(tab, true) end
	return tab
end

-- shows a tab's page and marks its sidebar row
function UI:Select(tab, quiet)
	local prev = self.current
	if prev == tab then return end
	self.current = tab
	if self.pane and self.paneMod and self.paneMod.tab ~= tab then self:ClosePanel() end
	for _, t in ipairs(self.tabs) do
		local on = t == tab
		t.view.Visible = on
		tween(t.rowB, .15, { BackgroundTransparency = on and .94 or 1 })
		tween(t.rowBar, .22, { Size = UDim2.fromOffset(3, on and 14 or 0) }, Enum.EasingStyle.Quart)
		t.rowInner.Position = UDim2.fromOffset(0, 0)
		tween(t.rowName, .15, { TextColor3 = on and T.text or T.sub })
		if t.rowIcon then tween(t.rowIcon, .15, { ImageColor3 = on and T.gradB or T.sub }) end
	end
	tab.body.CanvasPosition = Vector2.new(0, 0)
	task.defer(function() self:_regrid() end)
	if not quiet then self:_saveLayout() end
end

-- MODULE GRIDS ----------------------------------------------------------------------------------------------------------------
-- module cards go into a grid; a run of modules shares one grid, anything else on the page ends it
function UI:_gridFor(tab)
	local last
	for _, c in ipairs(tab.page:GetChildren()) do if c:IsA("GuiObject") then last = c end end
	if tab.grid and last == tab.grid then return tab.grid end
	local g = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, Parent = tab.page })
	local lay = new("UIGridLayout", { CellPadding = UDim2.fromOffset(GAP, GAP), CellSize = UDim2.new(1 / 3, -GAP * 2 / 3, 0, CARD_H), SortOrder = Enum.SortOrder.LayoutOrder, Parent = g })
	tab.grid = g
	table.insert(self.grids, { frame = g, layout = lay })
	g:GetPropertyChangedSignal("AbsoluteSize"):Connect(function() self:_regridOne(g, lay) end)
	return g
end

function UI:_regridOne(g, lay)
	local w = g.AbsoluteSize.X / self:_s()
	if w < 50 then return end
	local cols = math.max(1, math.floor((w + GAP) / (MIN_CARD + GAP)))
	local cs = UDim2.new(1 / cols, -GAP * (cols - 1) / cols, 0, CARD_H)
	if lay.CellSize ~= cs then lay.CellSize = cs end
end

function UI:_regrid() for _, g in ipairs(self.grids) do self:_regridOne(g.frame, g.layout) end end

-- SETTINGS PANE ---------------------------------------------------------------------------------------------------------------
function UI:_buildPane()
	local pane = new("Frame", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -14, 0, HEADER_H + 12), Size = UDim2.new(0, PANE_W, 1, -(HEADER_H + 26)), BorderSizePixel = 0, Visible = false, Parent = self.window }, { corner(14) })
	bind(self, pane, "BackgroundColor3", "panel")
	new("UIStroke", { Color = WHITE, Transparency = .91, Thickness = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Parent = pane })
	-- head: icon tile, name, "Tab • N settings", close
	local tile = new("Frame", { Position = UDim2.fromOffset(16, 16), Size = UDim2.fromOffset(36, 36), BackgroundColor3 = WHITE, BackgroundTransparency = .93, BorderSizePixel = 0, Parent = pane }, { corner(10) })
	new("UIStroke", { Color = WHITE, Transparency = .94, Thickness = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Parent = tile })
	local nameL = text(self, "", 15, "text", T.bold); nameL.Position = UDim2.fromOffset(62, 15); nameL.Size = UDim2.new(1, -110, 0, 20); nameL.TextWrapped = false; nameL.TextTruncate = Enum.TextTruncate.AtEnd; nameL.Parent = pane
	local metaL = text(self, "", 12, "dim"); metaL.Position = UDim2.fromOffset(62, 35); metaL.Size = UDim2.new(1, -110, 0, 16); metaL.TextWrapped = false; metaL.TextTruncate = Enum.TextTruncate.AtEnd; metaL.Parent = pane
	local close = closeButton(pane, 26, { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -14, 0, 18) })
	close.MouseButton1Click:Connect(function() Sfx.Play("click", .5); self:ClosePanel() end)
	local desc = text(self, "", 13, "sub"); desc.Position = UDim2.fromOffset(16, 66); desc.Size = UDim2.new(1, -32, 0, 0); desc.AutomaticSize = Enum.AutomaticSize.Y; desc.LineHeight = 1.1; desc.Parent = pane
	-- Enabled
	local enRow = new("TextButton", { Position = UDim2.fromOffset(16, 100), Size = UDim2.new(1, -32, 0, 40), BackgroundTransparency = 1, AutoButtonColor = false, Text = "", Parent = pane })
	local enL = text(self, "Enabled", 13, "text", T.semi); enL.Size = UDim2.new(1, -50, 1, 0); enL.TextWrapped = false; enL.Parent = enRow
	local _, setEn = makeSwitch(self, enRow, Vector2.new(1, .5), UDim2.new(1, 0, .5, 0), function() return self.paneMod ~= nil and self.paneMod.get() end)
	local enLine = hair(pane, { Position = UDim2.fromOffset(16, 140), Size = UDim2.new(1, -32, 0, 1) })
	enRow.MouseButton1Click:Connect(function() if self.paneMod then self.paneMod.set(not self.paneMod.get()) end end)
	-- the module's own settings
	local scroll = new("ScrollingFrame", { Position = UDim2.fromOffset(0, 141), Size = UDim2.new(1, 0, 1, -141), BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 2,
		AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new(), ScrollingDirection = Enum.ScrollingDirection.Y, Parent = pane })
	bind(self, scroll, "ScrollBarImageColor3", "off")
	local host = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, Parent = scroll }, { pad(16, 16, 2, 16) })
	local empty = text(self, "No settings — the switch above is all there is.", 12, "dim"); empty.Position = UDim2.fromOffset(16, 14); empty.Size = UDim2.new(1, -32, 0, 0); empty.AutomaticSize = Enum.AutomaticSize.Y; empty.Visible = false; empty.Parent = scroll

	local function place()
		local y = 66 + (desc.Text ~= "" and (desc.AbsoluteSize.Y / self:_s() + 8) or 0)
		enRow.Position = UDim2.fromOffset(16, y)
		enLine.Position = UDim2.fromOffset(16, y + 40)
		scroll.Position = UDim2.fromOffset(0, y + 41)
		scroll.Size = UDim2.new(1, 0, 1, -(y + 41))
	end
	desc:GetPropertyChangedSignal("AbsoluteSize"):Connect(place)

	self.pane = pane
	self.paneHost = host
	self.paneUI = { tile = tile, name = nameL, meta = metaL, desc = desc, setEn = setEn, empty = empty, scroll = scroll, place = place }
end

-- opens a module's settings in the pane (mod = an entry of win.modules)
function UI:OpenPanel(mod)
	if not mod or not mod.inner then return end
	local P = self.paneUI
	if self.paneMod and self.paneMod ~= mod then
		self.paneMod.inner.Visible = false
		if self.paneMod.markOpen then self.paneMod.markOpen(false) end
	end
	local was = self.paneMod ~= nil
	self.paneMod = mod
	mod.inner.Visible = true
	if mod.markOpen then mod.markOpen(true) end
	if mod.tab and self.current ~= mod.tab then self:Select(mod.tab, true) end
	P.name.Text = mod.title or mod.name
	local n = mod.count()
	P.meta.Text = ("%s  •  %d setting%s"):format(mod.tab and mod.tab.name or "Module", n, n == 1 and "" or "s")
	P.desc.Text = mod.desc or ""
	P.empty.Visible = n == 0
	P.setEn(mod.get(), false)
	for _, c in ipairs(P.tile:GetChildren()) do if c:IsA("ImageLabel") or c:IsA("TextLabel") then c:Destroy() end end
	local ic = mod.tab and mod.tab.icon and Icons.Make(P.tile, mod.tab.icon, 18, UDim2.fromScale(.5, .5))
	if ic then ic.AnchorPoint = Vector2.new(.5, .5); ic.ImageColor3 = T.text
	else
		local l = text(self, (mod.title or mod.name):sub(1, 1):upper(), 15, "text", T.bold, Enum.TextXAlignment.Center); l.Size = UDim2.fromScale(1, 1); l.Parent = P.tile
	end
	P.scroll.CanvasPosition = Vector2.new(0, 0)
	task.defer(P.place)
	if not was then
		self.pane.Visible = true
		self.pane.Position = UDim2.new(1, 10, 0, HEADER_H + 12)
		tween(self.pane, .3, { Position = UDim2.new(1, -14, 0, HEADER_H + 12) }, Enum.EasingStyle.Quint)
		tween(self.content, .3, { Size = UDim2.new(1, -(SIDE_W + 1 + PANE_W + 14), 1, -(HEADER_H + 1)) }, Enum.EasingStyle.Quint)
	end
end

function UI:ClosePanel()
	local mod = self.paneMod
	if not mod then return end
	self.paneMod = nil
	if mod.markOpen then mod.markOpen(false) end
	self:_closePopup()
	pcall(function() if self.openPicker then self.openPicker:Close() end end)
	tween(self.pane, .2, { Position = UDim2.new(1, 10, 0, HEADER_H + 12) }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	tween(self.content, .28, { Size = UDim2.new(1, -(SIDE_W + 1), 1, -(HEADER_H + 1)) }, Enum.EasingStyle.Quint)
	task.delay(.21, function()
		if self.paneMod == nil then self.pane.Visible = false; mod.inner.Visible = false end
	end)
end

-- a module changed state: the pane's switch, the active count, the module list
function UI:_modChanged(mod)
	if self.paneMod == mod then self.paneUI.setEn(mod.get(), true) end
	self:_refreshActive()
	self:_refreshArray()
end

function UI:_refreshActive()
	if not self.activeL then return end
	local n = 0
	for _, m in ipairs(self.modules) do if not m.hidden and m.get() then n = n + 1 end end
	local s = n .. " active"
	if self.activeL.Text ~= s then self.activeL.Text = s end
end

-- old API (floating-panel versions)
function UI:FoldAll() end
function UI:ResetLayout()
	self.window.Position = UDim2.fromScale(.5, .5)
	self:_saveLayout()
	self:Notify("Window re-centred", 2, "info")
end

-- SEARCH ----------------------------------------------------------------------------------------------------------------------
-- hides cards / rows that do not match; tabs without a match fade in the sidebar, and if the open tab has none the first tab
-- that does is opened
function UI:_search(q)
	q = q:lower():gsub("^%s+", ""):gsub("%s+$", "")
	if q == "" then
		for _, r in ipairs(self.rows) do r.frame.Visible = true end
		for _, sec in ipairs(self.sections) do
			if sec.collapsed then for _, fr in ipairs(sec.rows) do fr.Visible = false end end
		end
		for _, t in ipairs(self.tabs) do t.rowB.Visible = true end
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
	local first
	for _, t in ipairs(self.tabs) do
		t.rowB.Visible = hits[t] == true
		if hits[t] and not first then first = t end
	end
	if first and not hits[self.current] then self:Select(first, true) end
end

-- TOASTS ----------------------------------------------------------------------------------------------------------------------
-- kind colours: info = silver, on / success = green, off = red, warn = amber
local KINDS = {
	info = { color = Color3.fromRGB(194, 200, 210), sound = "notify" },
	success = { color = Color3.fromRGB(76, 217, 139), sound = "success" },
	on = { color = Color3.fromRGB(76, 217, 139), sound = nil },
	off = { color = Color3.fromRGB(255, 90, 106), sound = nil },
	warn = { color = Color3.fromRGB(242, 184, 75), sound = "warn" },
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

-- a dark plate (8 px corners, hairline): a small status dot in the kind's colour, the title, an optional muted second line, and a
-- thin timer bar along the bottom in the kind's colour. Slides in from the right, slides out. Plain colours (toasts are short-lived,
-- so no theme binds that would pile up).
function UI:Toast(title, subtitle, kind, seconds)
	local K = KINDS[kind or ""] or KINDS.info
	seconds = seconds or 2.5
	self.toastN = (self.toastN or 0) + 1
	local two = subtitle ~= nil and subtitle ~= ""
	-- the slot has a fixed width (so the card can slide inside it), the card hugs the right edge and sizes to its text
	local slot = new("Frame", { Size = UDim2.fromOffset(380, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, LayoutOrder = self.toastN, Parent = self.toasts })
	local card = new("Frame", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, 44, 0, 0), Size = UDim2.fromOffset(0, 0), AutomaticSize = Enum.AutomaticSize.XY, BackgroundColor3 = Color3.fromRGB(15, 18, 25), BackgroundTransparency = .06, BorderSizePixel = 0, Parent = slot }, { corner(8) })
	local st = new("UIStroke", { Color = WHITE, Transparency = .91, Thickness = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Parent = card })
	local content = new("Frame", { Size = UDim2.fromOffset(0, 0), AutomaticSize = Enum.AutomaticSize.XY, BackgroundTransparency = 1, Parent = card }, { pad(12, 18, two and 8 or 13, two and 11 or 15) })
	new("UISizeConstraint", { MinSize = Vector2.new(240, 0), MaxSize = Vector2.new(360, 200), Parent = content })
	new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, VerticalAlignment = Enum.VerticalAlignment.Center, Padding = UDim.new(0, 11), SortOrder = Enum.SortOrder.LayoutOrder, Parent = content })
	local dotRing = new("Frame", { Size = UDim2.fromOffset(16, 16), BackgroundColor3 = K.color, BackgroundTransparency = .82, BorderSizePixel = 0, LayoutOrder = 1, Parent = content }, { corner(8) })
	new("Frame", { AnchorPoint = Vector2.new(.5, .5), Position = UDim2.fromScale(.5, .5), Size = UDim2.fromOffset(6, 6), BackgroundColor3 = K.color, BorderSizePixel = 0, Parent = dotRing }, { corner(3) })
	local col = new("Frame", { Size = UDim2.fromOffset(0, 0), AutomaticSize = Enum.AutomaticSize.XY, BackgroundTransparency = 1, LayoutOrder = 2, Parent = content })
	new("UIListLayout", { Padding = UDim.new(0, 1), SortOrder = Enum.SortOrder.LayoutOrder, Parent = col })
	local tl = new("TextLabel", { BackgroundTransparency = 1, Size = UDim2.fromOffset(0, 17), AutomaticSize = Enum.AutomaticSize.XY, Text = tostring(title), Font = T.semi, TextSize = 13,
		TextColor3 = T.text, TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Left, LayoutOrder = 1, Parent = col })
	new("UISizeConstraint", { MaxSize = Vector2.new(290, 200), Parent = tl })
	if two then
		new("TextLabel", { BackgroundTransparency = 1, Size = UDim2.fromOffset(0, 15), AutomaticSize = Enum.AutomaticSize.X, Text = tostring(subtitle), Font = T.font, TextSize = 12,
			TextColor3 = T.sub, TextXAlignment = Enum.TextXAlignment.Left, LayoutOrder = 2, Parent = col })
	end
	local bar = new("Frame", { AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 12, 1, -4), Size = UDim2.new(1, -24, 0, 2), BackgroundColor3 = K.color, BackgroundTransparency = .25, BorderSizePixel = 0, ZIndex = 2, Parent = card }, { corner(1) })
	tween(card, .32, { Position = UDim2.new(1, 0, 0, 0) }, Enum.EasingStyle.Quint)
	task.delay(.05, function() tween(bar, seconds, { Size = UDim2.new(0, 0, 0, 2) }, Enum.EasingStyle.Linear) end)
	task.delay(seconds, function()
		if not slot.Parent then return end
		bar.Visible = false
		tween(card, .22, { Position = UDim2.new(1, 60, 0, 0), BackgroundTransparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		tween(st, .2, { Transparency = 1 })
		for _, d in ipairs(card:GetDescendants()) do
			if d:IsA("TextLabel") then tween(d, .18, { TextTransparency = 1 }) elseif d:IsA("Frame") then tween(d, .18, { BackgroundTransparency = 1 }) end
		end
		task.wait(.24)
		pcall(function() slot:Destroy() end)
	end)
	return tl
end

-- every message toast goes to the log as well
function UI:Notify(str, seconds, kind)
	str = tostring(str)
	kind = KINDS[kind or ""] and kind or guessKind(str)
	Log.Add(kind == "warn" and "warn" or "info", "toast", str)
	local snd = KINDS[kind].sound
	if snd then Sfx.Play(snd, .7) end
	return self:Toast(str, nil, kind, seconds or 3)
end

-- MODULE LIST (HUD) -----------------------------------------------------------------------------------------------------------
-- every module that is on, longest first, top right: very translucent dark plates with soft white text, no accent colour.
-- Rebuilt only when a module changes (never per frame).
function UI:_refreshArray()
	local arr = self.array
	if not arr then return end
	for _, c in ipairs(arr:GetChildren()) do if c:IsA("Frame") then c:Destroy() end end
	if not self.arrayOn then return end
	local list = {}
	for _, m in ipairs(self.modules) do
		if m.get() and not m.hidden then
			local nm = m.title or m.name
			local w = 0
			pcall(function() w = TextService:GetTextSize(nm, 13, T.semi, Vector2.new(1000, 40)).X end)
			list[#list + 1] = { name = nm, w = w }
		end
	end
	table.sort(list, function(a, b) return a.w > b.w end)
	for i, e in ipairs(list) do
		local r = new("Frame", { Size = UDim2.fromOffset(e.w + 22, 22), BackgroundColor3 = Color3.fromRGB(14, 16, 22), BackgroundTransparency = .4, BorderSizePixel = 0, LayoutOrder = i, Parent = arr }, { corner(6) })
		new("TextLabel", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Text = e.name, Font = T.semi, TextSize = 13,
			TextColor3 = Color3.fromRGB(226, 229, 235), Parent = r })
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
		tween(self.scale, .16, { Scale = self.baseScale * .96 })
		task.delay(.18, function() if not self.visible then self.root.Visible = false end end)
	end
end
function UI:Toggle() self:SetVisible(not self.visible) end

function UI:SetScale(s)
	self.baseScale = (self.autoScale or 1) * s
	self.root.Size = UDim2.fromScale(1 / self.baseScale, 1 / self.baseScale)
	tween(self.scale, .2, { Scale = self.baseScale })
	task.delay(.25, function() self:_fit() end)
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
	for _, t in ipairs(self.tabs) do
		pcall(t.refreshBadge)
		local on = t == self.current
		if t.rowIcon then t.rowIcon.ImageColor3 = on and T.gradB or T.sub end
		t.rowName.TextColor3 = on and T.text or T.sub
	end
	self:_refreshArray()
	return map
end

UI.Theme = T
return UI
