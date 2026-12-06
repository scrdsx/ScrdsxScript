-- UI controls (Feyzi): Section, Label, Button, TextBox, Choice (dropdown), Toggle, Slider, Keybind, LogBox. Panels are narrow, so
-- wide controls stack: the name on one line, the control full-width under it. Toggles, keybinds and labels stay on one line.
-- Numbers and keys use a monospace font; accents use the pink -> orange gradient. Module rows are in ui/module.lua, the colour
-- picker in ui/colorpicker.lua.
local UIS = game:GetService("UserInputService")
local Sfx = __import("core/sfx")
local B = __import("ui/base")
local T = B.T
local tween, new, corner, pad, bind, mkStroke, text, grad, makeSwitch = B.tween, B.new, B.corner, B.pad, B.bind, B.mkStroke, B.text, B.grad, B.makeSwitch
local row, rowLabel, register = B.row, B.rowLabel, B.register
local WHITE, BLACK = B.WHITE, B.BLACK

local M = {}

-- a stacked row: name on top, then whatever the caller puts in `slot` (full width)
local function stacked(self, name, slotH)
	local win = self.win
	local f, _, compact = row(self, name, 44)
	f.Size = UDim2.new(1, 0, 0, 0)
	new("UIListLayout", { Padding = UDim.new(0, 5), SortOrder = Enum.SortOrder.LayoutOrder, Parent = f })
	pad(8, 8, 7, 8).Parent = f
	local l = text(win, name, 12, compact and "sub" or "text"); l.Size = UDim2.new(1, -60, 0, 0); l.AutomaticSize = Enum.AutomaticSize.Y; l.LayoutOrder = 1
	local head = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, LayoutOrder = 1, Parent = f })
	l.Parent = head
	new("UISizeConstraint", { MinSize = Vector2.new(0, 15), Parent = l })
	local slot = new("Frame", { Size = UDim2.new(1, 0, 0, slotH), BackgroundTransparency = 1, LayoutOrder = 2, Parent = f })
	return f, head, slot, l, compact
end

function M:Section(o)
	local name = type(o) == "table" and o.Name or tostring(o)
	local win = self.win
	local f = new("Frame", { Size = UDim2.new(1, 0, 0, 24), BackgroundTransparency = 1, Parent = self.page })
	local l = text(win, name:upper(), 9, "dim", T.bold); l.Position = UDim2.fromOffset(8, 8); l.Size = UDim2.new(1, -16, 0, 12); l.TextWrapped = false; l.Parent = f
	l.AutomaticSize = Enum.AutomaticSize.X; l.Size = UDim2.fromOffset(0, 12)
	local rule = new("Frame", { AnchorPoint = Vector2.new(0, .5), Position = UDim2.new(0, 8, 0, 14), Size = UDim2.new(1, -16, 0, 1), BorderSizePixel = 0, ZIndex = 0, Parent = f })
	bind(win, rule, "BackgroundColor3", "stroke")
	if self.inModule then rule.Visible = false; l.Position = UDim2.fromOffset(8, 9); return { frame = f, Section = {} } end
	-- in a panel: click the heading to fold the lines under it
	local sec = { rows = {}, collapsed = type(o) == "table" and o.Collapsed == true }
	local chev = text(win, "", 9, "dim", T.mono, Enum.TextXAlignment.Right); chev.AnchorPoint = Vector2.new(1, 0); chev.Position = UDim2.new(1, -8, 0, 8); chev.Size = UDim2.fromOffset(80, 12); chev.TextWrapped = false; chev.Parent = f
	local function refreshHead() chev.Text = sec.collapsed and (#sec.rows .. " hidden +") or "" end
	sec.count = refreshHead
	l.BackgroundTransparency = 0; bind(win, l, "BackgroundColor3", "panel"); pad(0, 6, 0, 0).Parent = l -- the label sits on the rule
	local hit = new("TextButton", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = "", AutoButtonColor = false, Parent = f })
	hit.MouseEnter:Connect(function() tween(l, .12, { TextColor3 = T.text }) end)
	hit.MouseLeave:Connect(function() tween(l, .12, { TextColor3 = T.dim }) end)
	hit.MouseButton1Click:Connect(function()
		sec.collapsed = not sec.collapsed
		for _, r in ipairs(sec.rows) do r.Visible = not sec.collapsed end
		refreshHead()
	end)
	self.curSection = sec
	table.insert(win.sections, sec)
	table.insert(win.rows, { frame = f, name = "\0", tab = self.realTab or self })
	return { frame = f, Section = sec }
end

function M:Label(o)
	local win = self.win
	local f = row(self, o.Name, 40)
	local n = text(win, o.Name, 12, "sub"); n.Position = UDim2.fromOffset(8, 7); n.Size = UDim2.new(.5, -10, 0, 0); n.AutomaticSize = Enum.AutomaticSize.Y; n.Parent = f
	pad(0, 0, 0, 7).Parent = n
	local v = text(win, tostring(o.Value or "-"), 11, "text", T.mono, Enum.TextXAlignment.Right)
	v.Position = UDim2.new(.5, 0, 0, 8); v.Size = UDim2.new(.5, -8, 0, 0); v.AutomaticSize = Enum.AutomaticSize.Y; v.Parent = f
	return { Set = function(_, x) local s = tostring(x); if v.Text ~= s then v.Text = s end end, frame = f }
end

-- Button: a full-width soft button; hover draws a gradient outline, click flashes the gradient
function M:Button(o)
	local win = self.win
	local holder = new("Frame", { Size = UDim2.new(1, 0, 0, 34), BackgroundTransparency = 1, Parent = self.page }, { pad(4, 4, 3, 3) })
	if o.Order then holder.LayoutOrder = o.Order end
	local b = new("TextButton", { Size = UDim2.fromScale(1, 1), BorderSizePixel = 0, AutoButtonColor = false, Text = "", Parent = holder }, { corner(8) })
	bind(win, b, "BackgroundColor3", "elem")
	local st = new("UIStroke", { Thickness = 1, Color = WHITE, Transparency = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Parent = b })
	grad(win, st, 0)
	local flash = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = WHITE, BackgroundTransparency = 1, BorderSizePixel = 0, Parent = b }, { corner(8) })
	grad(win, flash, 0)
	local t = text(win, o.Name, 12, "text", T.semi, Enum.TextXAlignment.Center); t.Size = UDim2.new(1, -16, 1, 0); t.Position = UDim2.fromOffset(8, 0); t.TextWrapped = false; t.TextTruncate = Enum.TextTruncate.AtEnd; t.ZIndex = 2; t.Parent = b
	b.MouseEnter:Connect(function() tween(st, .15, { Transparency = .2 }); tween(b, .15, { BackgroundColor3 = T.hover }) end)
	b.MouseLeave:Connect(function() tween(st, .2, { Transparency = 1 }); tween(b, .2, { BackgroundColor3 = T.elem }) end)
	b.MouseButton1Click:Connect(function()
		Sfx.Play("click")
		flash.BackgroundTransparency = .55; tween(flash, .4, { BackgroundTransparency = 1 })
		if o.Callback then task.spawn(o.Callback) end
	end)
	if not self.inModule then B.track(self, holder, o.Name) end
	return {
		frame = holder,
		SetText = function(_, s) t.Text = s end,
		Destroy = function()
			for i, r in ipairs(win.rows) do if r.frame == holder then table.remove(win.rows, i); break end end
			local cs = self.curSection
			if cs then for i, fr in ipairs(cs.rows) do if fr == holder then table.remove(cs.rows, i); break end end end
			holder:Destroy()
		end,
	}
end

local function field(win, parent, auto)
	local bg = new(auto and "TextButton" or "Frame", { Size = UDim2.new(1, 0, 0, 26), BorderSizePixel = 0, Parent = parent }, { corner(7) })
	if auto then bg.AutoButtonColor = false; bg.Text = "" end
	bind(win, bg, "BackgroundColor3", "bg")
	local st = mkStroke(win, "stroke", 0); st.Parent = bg
	return bg, st
end

function M:TextBox(o)
	local win = self.win
	local f, _, slot = stacked(self, o.Name, 26)
	local bg, st = field(win, slot)
	local box = new("TextBox", { BackgroundTransparency = 1, Size = UDim2.new(1, -18, 1, 0), Position = UDim2.fromOffset(9, 0), Text = o.Default or "", PlaceholderText = o.Placeholder or "",
		Font = T.font, TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left, ClearTextOnFocus = false, ClipsDescendants = true, Parent = bg })
	bind(win, box, "TextColor3", "text"); bind(win, box, "PlaceholderColor3", "dim")
	box.Focused:Connect(function() tween(st, .12, { Color = T.accent }) end)
	box.FocusLost:Connect(function()
		tween(st, .15, { Color = T.stroke })
		if o.Callback then task.spawn(o.Callback, box.Text) end
	end)
	local obj = { frame = f }
	function obj:Get() return box.Text end
	function obj:Set(t, silent) box.Text = tostring(t); if not silent and o.Callback then task.spawn(o.Callback, box.Text) end end
	register(self, o, "text", obj)
	return obj
end

-- Choice: a dropdown under its name. Click opens the list; right-click steps back one option. Saved with the config.
function M:Choice(o)
	local win = self.win
	local f, _, slot = stacked(self, o.Name, 26)
	local opts_ = o.Options
	local idx = 1
	for i, v in ipairs(opts_) do if v == o.Default then idx = i end end
	local btn, bst = field(win, slot, true)
	local txt = text(win, "", 12, "text", T.semi); txt.Size = UDim2.new(1, -30, 1, 0); txt.Position = UDim2.fromOffset(9, 0); txt.TextWrapped = false; txt.TextTruncate = Enum.TextTruncate.AtEnd; txt.Parent = btn
	local arrow = text(win, "▾", 11, "dim", T.bold, Enum.TextXAlignment.Center); arrow.AnchorPoint = Vector2.new(1, .5); arrow.Position = UDim2.new(1, -5, .5, 0); arrow.Size = UDim2.fromOffset(18, 18); arrow.TextWrapped = false; arrow.Parent = btn
	local obj = { frame = f }
	local function show() txt.Text = tostring(opts_[idx]) end
	local function pickIdx(i, silent)
		idx = i
		show()
		if not silent then
			Sfx.Play("click", .5)
			if o.Callback then task.spawn(o.Callback, opts_[idx]) end
		end
	end
	function obj:Get() return opts_[idx] end
	function obj:Set(v, silent) for i, x in ipairs(opts_) do if x == v then pickIdx(i, silent); return end end end

	local function openList()
		win:_closePopup()
		local ov = win.overlay
		local catcher = new("TextButton", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = "", AutoButtonColor = false, ZIndex = 50, Parent = ov })
		local itemH = 26
		local hgt = math.min(#opts_ * itemH + 8, 250)
		local ap, as = btn.AbsolutePosition, btn.AbsoluteSize
		local vs = win.gui.AbsoluteSize
		local wdt = math.max(as.X, 160)
		local y = ap.Y + as.Y + 4
		if y + hgt > vs.Y - 8 then y = ap.Y - hgt - 4 end
		local list = new("ScrollingFrame", { Position = UDim2.fromOffset(math.clamp(ap.X, 8, vs.X - wdt - 8), y), Size = UDim2.fromOffset(wdt, hgt), BorderSizePixel = 0,
			BackgroundColor3 = T.panel, ScrollBarImageColor3 = T.off, ScrollBarThickness = 2, CanvasSize = UDim2.fromOffset(0, #opts_ * itemH + 8), ZIndex = 51, Parent = ov }, { corner(9), pad(4, 4, 4, 4) })
		new("UIStroke", { Color = T.off, Thickness = 1, Parent = list })
		new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Parent = list })
		for i, v in ipairs(opts_) do
			local cur = i == idx
			local it = new("TextButton", { Size = UDim2.new(1, 0, 0, itemH), BackgroundColor3 = cur and WHITE or T.hover, BackgroundTransparency = cur and .82 or 1, BorderSizePixel = 0, AutoButtonColor = false, Text = "", LayoutOrder = i, ZIndex = 52, Parent = list }, { corner(6) })
			if cur then new("UIGradient", { Color = ColorSequence.new(T.gradA, T.gradB), Transparency = NumberSequence.new(0, .6), Parent = it }) end
			local il = new("TextLabel", { BackgroundTransparency = 1, Position = UDim2.fromOffset(10, 0), Size = UDim2.new(1, -18, 1, 0), Text = tostring(v), TextSize = 12, Font = cur and T.semi or T.font,
				TextColor3 = cur and T.text or T.sub, TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 53, Parent = it })
			it.MouseEnter:Connect(function() if not cur then it.BackgroundTransparency = 0 end; il.TextColor3 = T.text end)
			it.MouseLeave:Connect(function() if not cur then it.BackgroundTransparency = 1; il.TextColor3 = T.sub end end)
			it.MouseButton1Click:Connect(function() win:_closePopup(); pickIdx(i) end)
		end
		list.CanvasPosition = Vector2.new(0, math.max(0, (idx - 4) * itemH))
		tween(arrow, .15, { Rotation = 180 })
		tween(bst, .12, { Color = T.accent })
		catcher.MouseButton1Click:Connect(function() win:_closePopup() end)
		catcher.MouseButton2Click:Connect(function() win:_closePopup() end)
		win.openPopup = function()
			pcall(function() catcher:Destroy(); list:Destroy() end)
			tween(arrow, .15, { Rotation = 0 }); tween(bst, .15, { Color = T.stroke })
		end
	end
	btn.MouseButton1Click:Connect(function() Sfx.Play("click", .4); openList() end)
	btn.MouseButton2Click:Connect(function() pickIdx((idx - 2) % #opts_ + 1) end)
	btn.MouseEnter:Connect(function() tween(bst, .12, { Color = T.off }) end)
	btn.MouseLeave:Connect(function() if win.openPopup == nil then tween(bst, .15, { Color = T.stroke }) end end)
	show()
	register(self, o, "choice", obj)
	return obj
end

function M:Toggle(o)
	local win = self.win
	local f, _, compact = row(self, o.Name, 44)
	local lbl = rowLabel(win, f, o.Name, 36, compact)
	local state = false
	local _, setSwitch = makeSwitch(win, f, Vector2.new(1, 0), UDim2.new(1, -8, 0, 7), function() return state end)
	local obj = {}
	local function apply(v, silent)
		state = v
		setSwitch(v, not silent)
		tween(lbl, .15, { TextColor3 = v and T.text or (compact and T.sub or T.text) })
		if not silent then
			Sfx.Play(v and "on" or "off")
			if o.Callback then task.spawn(o.Callback, v) end
		end
	end
	function obj:Set(v, silent) apply(v, silent) end
	function obj:Get() return state end
	local hit = new("TextButton", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = "", AutoButtonColor = false, Parent = f })
	hit.MouseButton1Click:Connect(function() apply(not state) end)
	apply(o.Default == true, true)
	bind(win, lbl, "TextColor3", function() return (state or not compact) and T.text or T.sub end)
	obj.frame, obj.hit = f, hit
	register(self, o, "toggle", obj)
	return obj
end

-- SLIDER ----------------------------------------------------------------------------------------------------------------------
-- name + value (monospace, accent) on one line, then a thin track with a gradient fill and a round white knob with a soft glow.
function M:Slider(o)
	local win = self.win
	local f, head, slot, _, compact = stacked(self, o.Name, 12)
	local val = text(win, "", 11, "accent", T.mono, Enum.TextXAlignment.Right); val.AnchorPoint = Vector2.new(1, 0); val.Position = UDim2.fromScale(1, 0); val.Size = UDim2.fromOffset(58, 15); val.TextWrapped = false; val.Parent = head
	local track = new("Frame", { AnchorPoint = Vector2.new(0, .5), Position = UDim2.fromScale(0, .5), Size = UDim2.new(1, 0, 0, 4), BorderSizePixel = 0, Parent = slot }, { corner(2) })
	bind(win, track, "BackgroundColor3", "off")
	local fill = new("Frame", { Size = UDim2.fromScale(0, 1), BackgroundColor3 = WHITE, BorderSizePixel = 0, Parent = track }, { corner(2) })
	grad(win, fill, 0)
	local knob = new("Frame", { AnchorPoint = Vector2.new(.5, .5), Position = UDim2.fromScale(0, .5), Size = UDim2.fromOffset(10, 10), BackgroundColor3 = WHITE, BorderSizePixel = 0, ZIndex = 2, Parent = track }, { corner(5) })
	local kst = new("UIStroke", { Thickness = 3, Transparency = .55, Parent = knob })
	bind(win, kst, "Color", "accent")
	local min, max, step = o.Min, o.Max, o.Step or 1
	local value
	local obj = {}
	local function fmt(v)
		local s
		if step < 1 then
			local dec = step < 0.1 and 2 or 1
			s = string.format("%." .. dec .. "f", v)
		else
			s = tostring(math.floor(v + 0.5))
		end
		return s .. (o.Suffix or "")
	end
	local function set(v, silent)
		v = math.clamp(math.floor((v - min) / step + .5) * step + min, min, max)
		value = v
		local p = (v - min) / (max - min)
		fill.Size = UDim2.fromScale(p, 1); knob.Position = UDim2.fromScale(p, .5)
		val.Text = fmt(v)
		if not silent and o.Callback then task.spawn(o.Callback, v) end
	end
	function obj:Set(v, silent) set(v, silent) end
	function obj:Get() return value end
	local dragging = false
	local function fromInput(i) set(min + math.clamp((i.Position.X - track.AbsolutePosition.X) / math.max(track.AbsoluteSize.X, 1), 0, 1) * (max - min)) end
	local hit = new("TextButton", { Size = UDim2.new(1, 0, 1, 12), Position = UDim2.fromOffset(0, -6), BackgroundTransparency = 1, Text = "", AutoButtonColor = false, Parent = slot })
	hit.InputBegan:Connect(function(i)
		if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
			dragging = true; tween(knob, .1, { Size = UDim2.fromOffset(13, 13) }); tween(kst, .1, { Transparency = .3 }); fromInput(i)
		end
	end)
	table.insert(win.conns, UIS.InputChanged:Connect(function(i)
		if dragging and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then fromInput(i) end
	end))
	table.insert(win.conns, UIS.InputEnded:Connect(function(i)
		if dragging and (i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch) then
			dragging = false; tween(knob, .1, { Size = UDim2.fromOffset(10, 10) }); tween(kst, .15, { Transparency = .55 }); Sfx.Play("click", .35)
		end
	end))
	set(o.Default or min, true)
	obj.frame = f
	register(self, o, "slider", obj)
	return obj
end

-- KEYBIND ---------------------------------------------------------------------------------------------------------------------
-- a small keycap on the right. Click, then press a key to bind it (Escape clears). Callback(key) gets an Enum.KeyCode or nil.
function M:Keybind(o)
	local win = self.win
	local f, _, compact = row(self, o.Name, 44)
	rowLabel(win, f, o.Name, 78, compact)
	local cap = new("Frame", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -6, 0, 4), Size = UDim2.fromOffset(0, 23), AutomaticSize = Enum.AutomaticSize.X, BorderSizePixel = 0, Parent = f }, { corner(6) })
	bind(win, cap, "BackgroundColor3", "off")
	local btn = new("TextButton", { Size = UDim2.new(0, 0, 1, -2), AutomaticSize = Enum.AutomaticSize.X, BorderSizePixel = 0, AutoButtonColor = false, Text = "", Parent = cap }, { corner(6), pad(8, 8, 0, 0) })
	bind(win, btn, "BackgroundColor3", "elem")
	local txt = text(win, "", 10, "text", T.mono, Enum.TextXAlignment.Center); txt.Size = UDim2.fromOffset(0, 21); txt.AutomaticSize = Enum.AutomaticSize.X; txt.TextWrapped = false; txt.Parent = btn
	new("UISizeConstraint", { MinSize = Vector2.new(22, 0), Parent = txt })
	local key, listening, conn = o.Default, false, nil
	local obj = {}
	local function show()
		txt.Text = listening and "…" or (key and key.Name:upper() or "NONE")
		tween(txt, .12, { TextColor3 = listening and T.accent or (key and T.text or T.dim) })
		tween(cap, .12, { BackgroundColor3 = listening and T.accent or T.off })
	end
	function obj:Get() return key end
	-- still "listening" for a moment after a bind, so the key you just chose does not also fire its action
	function obj:IsListening() return listening or os.clock() - (obj.boundAt or 0) < 0.25 end
	function obj:Set(k, silent) key = k; show(); if not silent and o.Callback then task.spawn(o.Callback, key) end end
	btn.MouseButton1Click:Connect(function()
		if listening then return end
		listening = true
		show()
		conn = UIS.InputBegan:Connect(function(i)
			if i.UserInputType ~= Enum.UserInputType.Keyboard then return end
			conn:Disconnect()
			key = (i.KeyCode ~= Enum.KeyCode.Escape) and i.KeyCode or nil
			listening = false
			obj.boundAt = os.clock()
			show()
			if o.Callback then task.spawn(o.Callback, key) end
		end)
		table.insert(win.conns, conn)
	end)
	show()
	obj.frame = f
	register(self, o, "key", obj)
	return obj
end

-- LOG BOX ---------------------------------------------------------------------------------------------------------------------
-- a fixed-height monospace console (newest at the bottom). obj:SetLines({ { t, level, src, msg }, ... }) redraws it.
local LEVEL = { info = "#A9A6B8", ok = "#8EE08A", warn = "#F0C060", error = "#F06A5C" }
function M:LogBox(o)
	local win = self.win
	local holder = new("Frame", { Size = UDim2.new(1, 0, 0, (o.Height or 260) + 8), BackgroundTransparency = 1, Parent = self.page }, { pad(4, 4, 2, 6) })
	local box = new("ScrollingFrame", { Size = UDim2.fromScale(1, 1), BorderSizePixel = 0, ScrollBarThickness = 2, AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new(), Parent = holder }, { corner(8) })
	bind(win, box, "BackgroundColor3", "bg"); bind(win, box, "ScrollBarImageColor3", "off")
	mkStroke(win, "stroke", 0).Parent = box
	local lbl = new("TextLabel", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Font = T.mono, TextSize = 10, RichText = true, TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top, LineHeight = 1.1, Text = "", Parent = box }, { pad(8, 8, 6, 8) })
	bind(win, lbl, "TextColor3", "sub")
	local function esc(s) return (s:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;")) end
	local obj = { frame = holder }
	function obj:SetLines(lines, maxShown)
		local out = {}
		local from = math.max(1, #lines - (maxShown or 80) + 1)
		for i = from, #lines do
			local l = lines[i]
			out[#out + 1] = ('<font color="#6A6778">%s</font> <font color="%s">%s</font> <font color="#C9C6D6">%s</font>  %s'):format(
				l.t, LEVEL[l.level] or LEVEL.info, l.level:upper():sub(1, 4), esc(l.src), esc(l.msg))
		end
		lbl.Text = #out > 0 and table.concat(out, "\n") or '<font color="#6A6778">nothing logged yet</font>'
		task.defer(function() box.CanvasPosition = Vector2.new(0, math.max(0, box.AbsoluteCanvasSize.Y - box.AbsoluteSize.Y)) end)
	end
	if not self.inModule then B.track(self, holder, o.Name or "log") end
	return obj
end

return M
