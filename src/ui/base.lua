-- UI base: small helpers every UI file uses (tween, new, corner, pad, bind, text, switch), the settings row shapes and the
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

-- switch (v8 "Carbon"): a squared track (6 px corners) with a squared knob. Off = graphite track, grey knob; on = accent track, dark
-- knob. One quick glide, colours cross-fade, no stretch, no bounce. The sound is the creamy thock.
local SW_W, SW_H, KNOB = 34, 20, 14
local function makeSwitch(win, parent, anchor, pos, getState)
	local sw = new("Frame", { AnchorPoint = anchor, Position = pos, Size = UDim2.fromOffset(SW_W, SW_H), BorderSizePixel = 0, Parent = parent }, { corner(6) })
	local st = new("UIStroke", { Thickness = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Parent = sw })
	local knob = new("Frame", { AnchorPoint = Vector2.new(.5, .5), Position = UDim2.new(0, 10, .5, 0), Size = UDim2.fromOffset(KNOB, KNOB), BorderSizePixel = 0, Parent = sw }, { corner(4) })
	local function trackColor() return getState() and T.accent or T.elem end
	local function strokeColor() return getState() and T.accent or T.off end
	local function knobColor() return getState() and T.bg or T.sub end
	bind(win, sw, "BackgroundColor3", trackColor)
	bind(win, st, "Color", strokeColor)
	bind(win, knob, "BackgroundColor3", knobColor)
	local function set(v, animate)
		local x = v and (SW_W - 10) or 10
		if animate then
			tween(sw, .2, { BackgroundColor3 = trackColor() }, Enum.EasingStyle.Sine)
			tween(st, .2, { Color = strokeColor() }, Enum.EasingStyle.Sine)
			tween(knob, .22, { BackgroundColor3 = knobColor(), Position = UDim2.new(0, x, .5, 0) }, Enum.EasingStyle.Quart)
		else
			sw.BackgroundColor3 = trackColor(); st.Color = strokeColor(); knob.BackgroundColor3 = knobColor()
			knob.Position = UDim2.new(0, x, .5, 0)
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

-- GROUPS: on a page, rows are not separate cards any more. Consecutive rows share one rounded group (panel colour, hairline border)
-- and are split by thin dividers, like a settings list. A Section starts a new group; module grids end the current one.
local function groupFor(tab)
	if tab.group and tab.group.frame.Parent then return tab.group end
	local win = tab.win
	local f = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BorderSizePixel = 0, Visible = false, Parent = tab.page }, { corner(8), pad(4, 4, 4, 4) })
	bind(win, f, "BackgroundColor3", "panel")
	mkStroke(win, "stroke", 0).Parent = f
	new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Parent = f })
	local g = { frame = f, rows = {}, sec = nil }
	table.insert(win.groups, g)
	tab.group = g
	return g
end

-- puts a page row into the current group (with a divider above it unless it is the first) and makes it searchable
local function groupAdd(tab, f, name)
	local win = tab.win
	local g = groupFor(tab)
	tab.grid = nil
	f.Parent = g.frame
	local line = new("Frame", { Position = UDim2.fromOffset(10, 0), Size = UDim2.new(1, -20, 0, 1), BorderSizePixel = 0, Visible = #g.rows > 0, Parent = f })
	bind(win, line, "BackgroundColor3", "stroke")
	table.insert(g.rows, f)
	g.frame.Visible = not (g.sec and g.sec.collapsed)
	table.insert(win.rows, { frame = f, name = name:lower(), tab = tab.realTab or tab, group = g })
	if g.sec and g.sec.count then g.sec.count() end
	return g
end

-- a settings row. Inside a module's settings drawer it is a flat line; on a page it is a line inside the current group.
local function row(tab, name, minH, fixed)
	local win = tab.win
	local compact = tab.inModule == true
	local f = new("Frame", {
		Size = UDim2.new(1, 0, 0, compact and (minH and math.max(minH - 10, 34) or 36) or (minH and minH - 4 or 44)),
		AutomaticSize = fixed and Enum.AutomaticSize.None or Enum.AutomaticSize.Y, BackgroundTransparency = 1, BorderSizePixel = 0,
	}, { corner(6) })
	bind(win, f, "BackgroundColor3", "elem")
	f.MouseEnter:Connect(function() tween(f, .12, { BackgroundTransparency = compact and .45 or .55 }) end)
	f.MouseLeave:Connect(function() tween(f, .15, { BackgroundTransparency = 1 }) end)
	if compact then
		f.Parent = tab.page
	else
		groupAdd(tab, f, name)
	end
	return f, nil, compact
end

local function rowLabel(win, f, str, rightRoom, compact)
	local l = text(win, str, 13, compact and "sub" or "text")
	l.Position = UDim2.fromOffset(compact and 10 or 12, compact and 9 or 12); l.Size = UDim2.new(1, -(rightRoom + (compact and 20 or 24)), 0, 0); l.AutomaticSize = Enum.AutomaticSize.Y; l.Parent = f
	new("UISizeConstraint", { MinSize = Vector2.new(0, compact and 18 or 20), Parent = l })
	-- bottom padding so a wrapped label still leaves room under it
	pad(0, 0, 0, compact and 9 or 12).Parent = l
	return l
end

return {
	T = T, WHITE = WHITE, BLACK = BLACK, tween = tween, new = new, corner = corner, pad = pad, guiParent = guiParent,
	bind = bind, mkStroke = mkStroke, text = text, makeSwitch = makeSwitch, register = register, colorHex = colorHex, hexColor = hexColor,
	row = row, rowLabel = rowLabel, groupFor = groupFor, groupAdd = groupAdd,
}
