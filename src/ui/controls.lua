-- UI controls (dashboard): Section, Label, Button, TextBox, Choice (dropdown), Toggle, Slider, Keybind, LogBox.
-- On a page every control is a dark rounded card; in a module's settings pane it is a bare line with a hairline under it.
-- Toggles, keybinds, labels and colour swatches sit on one line (name left, control right). Sliders, text boxes and dropdowns
-- stack: name + value on top, the control full-width under it. Module cards are in ui/module.lua, the colour picker in
-- ui/colorpicker.lua.
local UIS = game:GetService("UserInputService")
local Sfx = __import("core/sfx")
local B = __import("ui/base")
local T = B.T
local tween, new, corner, pad, bind, text, makeSwitch = B.tween, B.new, B.corner, B.pad, B.bind, B.text, B.makeSwitch
local row, rowLabel, register, inset = B.row, B.rowLabel, B.register, B.inset
local WHITE = B.WHITE
local MENU_BG = Color3.fromRGB(12, 14, 18)

local M = {}

-- a stacked row: name (and optional value on the right) on top, then whatever the caller puts in `slot` (full width)
local function stacked(self, name, slotH)
	local win = self.win
	local f, _, compact = row(self, name, 40)
	f.Size = UDim2.new(1, 0, 0, 0)
	local x = inset(compact)
	new("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder, Parent = f })
	pad(x, x, 11, 13).Parent = f
	local head = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, LayoutOrder = 1, Parent = f })
	local l = text(win, name, 13, "text"); l.Size = UDim2.new(1, -70, 0, 0); l.AutomaticSize = Enum.AutomaticSize.Y; l.Parent = head
	new("UISizeConstraint", { MinSize = Vector2.new(0, 18), Parent = l })
	local slot = new("Frame", { Size = UDim2.new(1, 0, 0, slotH), BackgroundTransparency = 1, LayoutOrder = 2, Parent = f })
	return f, head, slot, l, compact
end

-- SECTION: a small upper-case heading. On a page a click folds the cards under it.
function M:Section(o)
	local name = type(o) == "table" and o.Name or tostring(o)
	local win = self.win
	local f = new("Frame", { Size = UDim2.new(1, 0, 0, self.inModule and 30 or 26), BackgroundTransparency = 1, Parent = self.page })
	local l = text(win, name:upper(), 10, "dim", T.bold); l.AnchorPoint = Vector2.new(0, 1); l.Position = UDim2.new(0, self.inModule and 0 or 4, 1, -6); l.Size = UDim2.new(1, -90, 0, 12); l.TextWrapped = false; l.Parent = f
	if self.inModule then return { frame = f, Section = {} } end
	local sec = { rows = {}, collapsed = type(o) == "table" and o.Collapsed == true }
	local chev = text(win, "", 10, "dim", T.font, Enum.TextXAlignment.Right); chev.AnchorPoint = Vector2.new(1, 1); chev.Position = UDim2.new(1, -4, 1, -6); chev.Size = UDim2.fromOffset(90, 12); chev.TextWrapped = false; chev.Parent = f
	local function refreshHead() chev.Text = sec.collapsed and (#sec.rows .. " hidden  +") or "" end
	sec.count = refreshHead
	local hit = new("TextButton", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = "", AutoButtonColor = false, Parent = f })
	hit.MouseEnter:Connect(function() tween(l, .12, { TextColor3 = T.sub }) end)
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
	local f, _, compact = row(self, o.Name, 40)
	local x = inset(compact)
	local n = text(win, o.Name, 13, "sub"); n.Position = UDim2.fromOffset(x, 11); n.Size = UDim2.new(.5, -x, 0, 0); n.AutomaticSize = Enum.AutomaticSize.Y; n.Parent = f
	pad(0, 0, 0, 11).Parent = n
	local v = text(win, tostring(o.Value or "-"), 12, "text", T.semi, Enum.TextXAlignment.Right)
	v.Position = UDim2.new(.5, 0, 0, 12); v.Size = UDim2.new(.5, -x, 0, 0); v.AutomaticSize = Enum.AutomaticSize.Y; v.Parent = f
	return { Set = function(_, s) s = tostring(s); if v.Text ~= s then v.Text = s end end, frame = f }
end

-- BUTTON: a quiet secondary button (faint white fill + hairline), brighter on hover, a short flash on click
function M:Button(o)
	local win = self.win
	local holder = new("Frame", { Size = UDim2.new(1, 0, 0, self.inModule and 44 or 34), BackgroundTransparency = 1, Parent = self.page }, { pad(0, 0, self.inModule and 6 or 0, self.inModule and 6 or 0) })
	if o.Order then holder.LayoutOrder = o.Order end
	local b = new("TextButton", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = WHITE, BackgroundTransparency = .95, BorderSizePixel = 0, AutoButtonColor = false, Text = "", Parent = holder }, { corner(9) })
	local st = new("UIStroke", { Color = WHITE, Thickness = 1, Transparency = .92, ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Parent = b })
	local t = text(win, o.Name, 13, "text", T.semi, Enum.TextXAlignment.Center); t.Size = UDim2.new(1, -20, 1, 0); t.Position = UDim2.fromOffset(10, 0); t.TextWrapped = false; t.TextTruncate = Enum.TextTruncate.AtEnd; t.Parent = b
	b.MouseEnter:Connect(function() tween(b, .12, { BackgroundTransparency = .91 }); tween(st, .12, { Transparency = .84 }) end)
	b.MouseLeave:Connect(function() tween(b, .15, { BackgroundTransparency = .95 }); tween(st, .15, { Transparency = .92 }) end)
	b.MouseButton1Click:Connect(function()
		Sfx.Play("click")
		b.BackgroundTransparency = .8; tween(b, .35, { BackgroundTransparency = .91 })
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

-- an input field: faint white fill, hairline that lights up in the accent while focused / open
local function field(parent, auto)
	local bg = new(auto and "TextButton" or "Frame", { Size = UDim2.new(1, 0, 0, 30), BackgroundColor3 = WHITE, BackgroundTransparency = .955, BorderSizePixel = 0, Parent = parent }, { corner(9) })
	if auto then bg.AutoButtonColor = false; bg.Text = "" end
	local st = new("UIStroke", { Color = WHITE, Thickness = 1, Transparency = .92, ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Parent = bg })
	return bg, st
end
local function focus(st, on) tween(st, .14, { Color = on and T.accent or WHITE, Transparency = on and .3 or .92 }) end

function M:TextBox(o)
	local win = self.win
	local f, _, slot = stacked(self, o.Name, 30)
	local bg, st = field(slot)
	local box = new("TextBox", { BackgroundTransparency = 1, Size = UDim2.new(1, -24, 1, 0), Position = UDim2.fromOffset(12, 0), Text = o.Default or "", PlaceholderText = o.Placeholder or "",
		Font = T.font, TextSize = 13, TextXAlignment = Enum.TextXAlignment.Left, ClearTextOnFocus = false, ClipsDescendants = true, Parent = bg })
	bind(win, box, "TextColor3", "text"); bind(win, box, "PlaceholderColor3", "dim")
	box.Focused:Connect(function() focus(st, true) end)
	box.FocusLost:Connect(function()
		focus(st, false)
		if o.Callback then task.spawn(o.Callback, box.Text) end
	end)
	local obj = { frame = f }
	function obj:Get() return box.Text end
	function obj:Set(t, silent) box.Text = tostring(t); if not silent and o.Callback then task.spawn(o.Callback, box.Text) end end
	register(self, o, "text", obj)
	return obj
end

-- CHOICE: a dropdown under its name. Click opens a dark menu with a tick on the current option; right-click steps back one option.
function M:Choice(o)
	local win = self.win
	local f, _, slot = stacked(self, o.Name, 30)
	local opts_ = o.Options
	local idx = 1
	for i, v in ipairs(opts_) do if v == o.Default then idx = i end end
	local btn, bst = field(slot, true)
	local txt = text(win, "", 13, "text"); txt.Size = UDim2.new(1, -40, 1, 0); txt.Position = UDim2.fromOffset(12, 0); txt.TextWrapped = false; txt.TextTruncate = Enum.TextTruncate.AtEnd; txt.Parent = btn
	local arrow = text(win, "▾", 12, "sub", T.bold, Enum.TextXAlignment.Center); arrow.AnchorPoint = Vector2.new(1, .5); arrow.Position = UDim2.new(1, -8, .5, 0); arrow.Size = UDim2.fromOffset(18, 18); arrow.TextWrapped = false; arrow.Parent = btn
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
		local itemH = 28
		local hgt = math.min(#opts_ * itemH + 10, 260)
		local ap, as = btn.AbsolutePosition, btn.AbsoluteSize
		local vs = win.gui.AbsoluteSize
		local wdt = math.max(as.X, 170)
		local y = ap.Y + as.Y + 6
		if y + hgt > vs.Y - 8 then y = ap.Y - hgt - 6 end
		local list = new("ScrollingFrame", { Position = UDim2.fromOffset(math.clamp(ap.X, 8, vs.X - wdt - 8), y), Size = UDim2.fromOffset(wdt, hgt), BorderSizePixel = 0,
			BackgroundColor3 = MENU_BG, BackgroundTransparency = .03, ScrollBarImageColor3 = T.off, ScrollBarThickness = 2, CanvasSize = UDim2.fromOffset(0, #opts_ * itemH + 10), ZIndex = 51, Parent = ov }, { corner(10), pad(5, 5, 5, 5) })
		new("UIStroke", { Color = WHITE, Transparency = .9, Thickness = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Parent = list })
		new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Parent = list })
		for i, v in ipairs(opts_) do
			local cur = i == idx
			local it = new("TextButton", { Size = UDim2.new(1, 0, 0, itemH), BackgroundColor3 = WHITE, BackgroundTransparency = cur and .93 or 1, BorderSizePixel = 0, AutoButtonColor = false, Text = "", LayoutOrder = i, ZIndex = 52, Parent = list }, { corner(7) })
			local il = new("TextLabel", { BackgroundTransparency = 1, Position = UDim2.fromOffset(10, 0), Size = UDim2.new(1, -34, 1, 0), Text = tostring(v), TextSize = 13, Font = cur and T.semi or T.font,
				TextColor3 = cur and T.text or T.sub, TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd, ZIndex = 53, Parent = it })
			if cur then
				new("TextLabel", { BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -8, 0, 0), Size = UDim2.new(0, 16, 1, 0), Text = "✓", TextSize = 12, Font = T.bold,
					TextColor3 = T.accent, ZIndex = 53, Parent = it })
			end
			it.MouseEnter:Connect(function() if not cur then it.BackgroundTransparency = .96 end; il.TextColor3 = T.text end)
			it.MouseLeave:Connect(function() if not cur then it.BackgroundTransparency = 1; il.TextColor3 = T.sub end end)
			it.MouseButton1Click:Connect(function() win:_closePopup(); pickIdx(i) end)
		end
		list.CanvasPosition = Vector2.new(0, math.max(0, (idx - 4) * itemH))
		tween(arrow, .15, { Rotation = 180 })
		focus(bst, true)
		catcher.MouseButton1Click:Connect(function() win:_closePopup() end)
		catcher.MouseButton2Click:Connect(function() win:_closePopup() end)
		win.openPopup = function()
			pcall(function() catcher:Destroy(); list:Destroy() end)
			tween(arrow, .15, { Rotation = 0 }); focus(bst, false)
		end
	end
	btn.MouseButton1Click:Connect(function() Sfx.Play("click", .4); openList() end)
	btn.MouseButton2Click:Connect(function() pickIdx((idx - 2) % #opts_ + 1) end)
	btn.MouseEnter:Connect(function() if win.openPopup == nil then tween(btn, .12, { BackgroundTransparency = .93 }) end end)
	btn.MouseLeave:Connect(function() tween(btn, .15, { BackgroundTransparency = .955 }) end)
	show()
	register(self, o, "choice", obj)
	return obj
end

-- TOGGLE: name on the left, the 36 x 18 switch on the right; the whole line is the hit area
function M:Toggle(o)
	local win = self.win
	local f, _, compact = row(self, o.Name, 40)
	rowLabel(win, f, o.Name, 40, compact)
	local state = false
	local _, setSwitch = makeSwitch(win, f, Vector2.new(1, 0), UDim2.new(1, -inset(compact), 0, 11), function() return state end)
	local obj = {}
	local function apply(v, silent)
		state = v
		setSwitch(v, not silent)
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
	obj.frame, obj.hit = f, hit
	register(self, o, "toggle", obj)
	return obj
end

-- SLIDER ----------------------------------------------------------------------------------------------------------------------
-- name left, value right; under it a 4 px track (faint white) with an accent fill and a white knob that grows while dragged.
function M:Slider(o)
	local win = self.win
	local f, head, slot = stacked(self, o.Name, 14)
	local val = text(win, "", 12, "sub", T.semi, Enum.TextXAlignment.Right); val.AnchorPoint = Vector2.new(1, 0); val.Position = UDim2.fromScale(1, 0); val.Size = UDim2.fromOffset(66, 18); val.TextWrapped = false; val.Parent = head
	local track = new("Frame", { AnchorPoint = Vector2.new(0, .5), Position = UDim2.fromScale(0, .5), Size = UDim2.new(1, 0, 0, 4), BackgroundColor3 = WHITE, BackgroundTransparency = .9, BorderSizePixel = 0, Parent = slot }, { corner(2) })
	local fill = new("Frame", { Size = UDim2.fromScale(0, 1), BorderSizePixel = 0, Parent = track }, { corner(2) })
	bind(win, fill, "BackgroundColor3", "accent")
	local knob = new("Frame", { AnchorPoint = Vector2.new(.5, .5), Position = UDim2.fromScale(0, .5), Size = UDim2.fromOffset(12, 12), BackgroundColor3 = WHITE, BorderSizePixel = 0, ZIndex = 2, Parent = track }, { corner(6) })
	new("UIStroke", { Thickness = 2, Color = Color3.fromRGB(14, 17, 24), Transparency = .3, Parent = knob })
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
	local hit = new("TextButton", { Size = UDim2.new(1, 0, 1, 14), Position = UDim2.fromOffset(0, -7), BackgroundTransparency = 1, Text = "", AutoButtonColor = false, Parent = slot })
	hit.InputBegan:Connect(function(i)
		if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
			dragging = true; tween(knob, .1, { Size = UDim2.fromOffset(15, 15) }); tween(val, .1, { TextColor3 = T.text }); fromInput(i)
		end
	end)
	table.insert(win.conns, UIS.InputChanged:Connect(function(i)
		if dragging and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then fromInput(i) end
	end))
	table.insert(win.conns, UIS.InputEnded:Connect(function(i)
		if dragging and (i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch) then
			dragging = false; tween(knob, .1, { Size = UDim2.fromOffset(12, 12) }); tween(val, .15, { TextColor3 = T.sub }); Sfx.Play("click", .35)
		end
	end))
	set(o.Default or min, true)
	obj.frame = f
	register(self, o, "slider", obj)
	return obj
end

-- KEYBIND ---------------------------------------------------------------------------------------------------------------------
-- a small pill on the right. Click, then press a key to bind it (Escape clears). Callback(key) gets an Enum.KeyCode or nil.
function M:Keybind(o)
	local win = self.win
	local f, _, compact = row(self, o.Name, 40)
	rowLabel(win, f, o.Name, 84, compact)
	local btn = new("TextButton", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -inset(compact), 0, 9), Size = UDim2.fromOffset(0, 22), AutomaticSize = Enum.AutomaticSize.X,
		BackgroundColor3 = WHITE, BackgroundTransparency = .94, BorderSizePixel = 0, AutoButtonColor = false, Text = "", Parent = f }, { corner(11), pad(10, 10, 0, 0) })
	local st = new("UIStroke", { Color = WHITE, Thickness = 1, Transparency = .92, ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Parent = btn })
	local txt = text(win, "", 11, "sub", T.semi, Enum.TextXAlignment.Center); txt.Size = UDim2.fromOffset(0, 22); txt.AutomaticSize = Enum.AutomaticSize.X; txt.TextWrapped = false; txt.Parent = btn
	new("UISizeConstraint", { MinSize = Vector2.new(24, 0), Parent = txt })
	local key, listening, conn = o.Default, false, nil
	local obj = {}
	local function show()
		txt.Text = listening and "press a key" or (key and key.Name or "None")
		tween(txt, .12, { TextColor3 = listening and T.text or (key and T.text or T.dim) })
		focus(st, listening)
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
local LEVEL = { info = "#A4ABB8", ok = "#4CD98B", warn = "#F2B84B", error = "#FF5A6A" }
function M:LogBox(o)
	local win = self.win
	local holder = new("Frame", { Size = UDim2.new(1, 0, 0, (o.Height or 260)), BackgroundTransparency = 1, Parent = self.page })
	local box = new("ScrollingFrame", { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.fromRGB(10, 12, 17), BorderSizePixel = 0, ScrollBarThickness = 2, AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new(), Parent = holder }, { corner(10) })
	bind(win, box, "ScrollBarImageColor3", "off")
	new("UIStroke", { Color = WHITE, Transparency = .93, Thickness = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Parent = box })
	local lbl = new("TextLabel", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, Font = T.mono, TextSize = 11, RichText = true, TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top, LineHeight = 1.15, Text = "", Parent = box }, { pad(12, 12, 10, 12) })
	bind(win, lbl, "TextColor3", "sub")
	local function esc(s) return (s:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;")) end
	local obj = { frame = holder }
	function obj:SetLines(lines, maxShown)
		local out = {}
		local from = math.max(1, #lines - (maxShown or 80) + 1)
		for i = from, #lines do
			local l = lines[i]
			out[#out + 1] = ('<font color="#626874">%s</font>  <font color="%s">%s</font>  <font color="#D4D8E0">%s</font>  %s'):format(
				l.t, LEVEL[l.level] or LEVEL.info, l.level:upper():sub(1, 4), esc(l.src), esc(l.msg))
		end
		lbl.Text = #out > 0 and table.concat(out, "\n") or '<font color="#626874">nothing logged yet</font>'
		task.defer(function() box.CanvasPosition = Vector2.new(0, math.max(0, box.AbsoluteCanvasSize.Y - box.AbsoluteSize.Y)) end)
	end
	if not self.inModule then B.track(self, holder, o.Name or "log") end
	return obj
end

return M
