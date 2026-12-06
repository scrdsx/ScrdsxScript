-- UI base: small helpers every UI file uses (tween, new, corner, pad, bind, text, gradient, switch), the settings row shape and the
-- settings registry (every Toggle / Slider / Keybind / Choice is remembered under "Tab/Module/Name" for configs).
local TweenService = game:GetService("TweenService")
local Players = game:GetService("Players")
local Theme = __import("ui/theme")
local T = Theme.T
local WHITE, BLACK = Color3.new(1, 1, 1), Color3.new(0, 0, 0)

local function tween(o, t, p, style, dir)
	local tw = TweenService:Create(o, TweenInfo.new(t, style or Enum.EasingStyle.Quint, dir or Enum.EasingDirection.Out), p)
	tw:Play()
	return tw
end

local function new(class, props, children)
	local i = Instance.new(class)
	for k, v in pairs(props or {}) do i[k] = v end
	for _, c in ipairs(children or {}) do c.Parent = i end
	return i
end
local function corner(r) return new("UICorner", { CornerRadius = UDim.new(0, r) }) end
local function pad(l, r, t, b) return new("UIPadding", { PaddingLeft = UDim.new(0, l or 0), PaddingRight = UDim.new(0, r or l or 0), PaddingTop = UDim.new(0, t or 0), PaddingBottom = UDim.new(0, b or t or 0) }) end

local function guiParent()
	local ok, h = pcall(function() return gethui and gethui() end)
	if ok and h then return h end
	ok, h = pcall(function() return game:GetService("CoreGui") end)
	if ok and h then return h end
	return Players.LocalPlayer:WaitForChild("PlayerGui")
end

-- bind(win, instance, "Property", "tokenName" | function() return value end): set now, and again whenever the theme changes
local function bind(win, inst, prop, f)
	local fn = type(f) == "string" and function() return T[f] end or f
	inst[prop] = fn()
	win.binds[#win.binds + 1] = { inst, prop, fn }
	return inst
end

local function mkStroke(win, key, transparency)
	local s = new("UIStroke", { Thickness = 1, Transparency = transparency or 0, ApplyStrokeMode = Enum.ApplyStrokeMode.Border })
	bind(win, s, "Color", key or "stroke")
	return s
end

local function text(win, str, size, key, font, align)
	local l = new("TextLabel", {
		BackgroundTransparency = 1, Text = str, TextSize = size or 13, Font = font or T.font, TextXAlignment = align or Enum.TextXAlignment.Left,
		TextWrapped = true, TextTruncate = Enum.TextTruncate.None, RichText = false,
	})
	bind(win, l, "TextColor3", key or "text")
	return l
end

-- the accent gradient (gradA -> gradB) on anything white: frames, strokes, text. Follows the theme.
local function grad(win, parent, rotation, transparency)
	local g = new("UIGradient", { Rotation = rotation or 0, Parent = parent })
	if transparency then g.Transparency = transparency end
	bind(win, g, "Color", function() return ColorSequence.new(T.gradA, T.gradB) end)
	return g
end

-- switch (dashboard): a 36 x 18 pill. Off = a faint white track with a grey knob; on = the accent with a white knob. The knob eases
-- across, colours fade. The sound is the creamy thock.
local SW_W, SW_H, KNOB = 36, 18, 14
local KNOB_OFF = Color3.fromRGB(180, 185, 194)
local function makeSwitch(win, parent, anchor, pos, getState)
	local sw = new("Frame", { AnchorPoint = anchor, Position = pos, Size = UDim2.fromOffset(SW_W, SW_H), BackgroundColor3 = WHITE, BackgroundTransparency = .88, BorderSizePixel = 0, Parent = parent }, { corner(SW_H) })
	local st = new("UIStroke", { Color = WHITE, Thickness = 1, Transparency = .9, ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Parent = sw })
	local knob = new("Frame", { AnchorPoint = Vector2.new(.5, .5), Position = UDim2.new(0, SW_H / 2, .5, 0), Size = UDim2.fromOffset(KNOB, KNOB), BackgroundColor3 = KNOB_OFF, BorderSizePixel = 0, ZIndex = sw.ZIndex + 1, Parent = sw }, { corner(KNOB) })
	bind(win, sw, "BackgroundColor3", function() return getState() and T.accent or WHITE end)
	local function set(v, animate)
		local x = v and (SW_W - SW_H / 2) or SW_H / 2
		local p1 = { BackgroundColor3 = v and T.accent or WHITE, BackgroundTransparency = v and 0 or .88 }
		local p2 = { BackgroundColor3 = v and WHITE or KNOB_OFF, Position = UDim2.new(0, x, .5, 0) }
		local p3 = { Transparency = v and .8 or .9 }
		if animate then
			tween(sw, .2, p1, Enum.EasingStyle.Sine); tween(knob, .24, p2, Enum.EasingStyle.Quart); tween(st, .2, p3)
		else
			for k, x_ in pairs(p1) do sw[k] = x_ end
			for k, x_ in pairs(p2) do knob[k] = x_ end
			st.Transparency = p3.Transparency
		end
	end
	return sw, set
end

-- settings registry: every Toggle / Slider / Keybind is remembered under "Tab/Module/Name" so a whole config can be saved and applied
local function register(self, o, kind, obj)
	if o.NoSave then return end
	local win = self.win
	local id = (self.realTab or self).name .. "/" .. (self.modName and (self.modName .. "/") or "") .. o.Name
	if win.flags[id] then
		local n = 2
		while win.flags[id .. "#" .. n] do n = n + 1 end
		id = id .. "#" .. n
	end
	win.flags[id] = { kind = kind, obj = obj }
end

local function colorHex(c) return string.format("#%02X%02X%02X", math.floor(c.R * 255 + .5), math.floor(c.G * 255 + .5), math.floor(c.B * 255 + .5)) end
local function hexColor(t)
	t = tostring(t or ""):gsub("[#%s]", "")
	if #t ~= 6 or not t:match("^%x+$") then return nil end
	return Color3.fromRGB(tonumber(t:sub(1, 2), 16), tonumber(t:sub(3, 4), 16), tonumber(t:sub(5, 6), 16))
end

-- a page-level line (directly in a panel): searchable, and hidden with its section when the section is folded
local function track(tab, f, name)
	local win = tab.win
	table.insert(win.rows, { frame = f, name = name:lower(), tab = tab.realTab or tab })
	local cs = tab.curSection
	if cs then
		table.insert(cs.rows, f)
		if cs.collapsed then f.Visible = false end
		if cs.count then cs.count() end
	end
end

-- how far controls sit from a row's sides: rows on a page are cards (14 px in), rows in the settings pane are bare lines (0)
local function inset(compact) return compact and 0 or 14 end

-- a settings row. On a page: a card with a soft hover, tracked for search / sections. In a module's settings pane: a bare line with a
-- hairline under it (not tracked).
local function row(tab, name, minH, fixed)
	local win = tab.win
	local compact = tab.inModule == true
	local f = new("Frame", {
		Size = UDim2.new(1, 0, 0, math.max(minH or 40, 40)), AutomaticSize = fixed and Enum.AutomaticSize.None or Enum.AutomaticSize.Y,
		BackgroundTransparency = compact and 1 or 0, BorderSizePixel = 0, Parent = tab.page,
	}, { corner(10) })
	if compact then
		new("Frame", { AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.new(1, 0, 0, 1), BackgroundColor3 = WHITE, BackgroundTransparency = .93, BorderSizePixel = 0, Parent = f })
	else
		bind(win, f, "BackgroundColor3", "panel")
		new("UIStroke", { Color = WHITE, Transparency = .935, Thickness = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Parent = f })
		f.MouseEnter:Connect(function() tween(f, .12, { BackgroundColor3 = T.elem }) end)
		f.MouseLeave:Connect(function() tween(f, .15, { BackgroundColor3 = T.panel }) end)
		track(tab, f, name)
	end
	return f, nil, compact
end

-- the name on the left of a row; rightRoom = space kept free for the control on the right
local function rowLabel(win, f, str, rightRoom, compact)
	local x = inset(compact)
	local l = text(win, str, 13, "text")
	l.Position = UDim2.fromOffset(x, 11); l.Size = UDim2.new(1, -(rightRoom + x * 2 + 6), 0, 0); l.AutomaticSize = Enum.AutomaticSize.Y; l.Parent = f
	new("UISizeConstraint", { MinSize = Vector2.new(0, 18), Parent = l })
	pad(0, 0, 0, 11).Parent = l
	return l
end

return {
	T = T, WHITE = WHITE, BLACK = BLACK, tween = tween, new = new, corner = corner, pad = pad, guiParent = guiParent,
	bind = bind, mkStroke = mkStroke, text = text, grad = grad, makeSwitch = makeSwitch, register = register, colorHex = colorHex, hexColor = hexColor,
	row = row, rowLabel = rowLabel, track = track, inset = inset,
}
