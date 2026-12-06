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

-- switch (Feyzi): a slim pill; off = graphite with a grey knob, on = the pink -> orange gradient with a white knob and a soft glow
-- ring. The knob eases across; colours fade. The sound is the creamy thock.
local SW_W, SW_H, KNOB = 30, 16, 12
local function makeSwitch(win, parent, anchor, pos, getState)
	local sw = new("Frame", { AnchorPoint = anchor, Position = pos, Size = UDim2.fromOffset(SW_W, SW_H), BackgroundColor3 = WHITE, BorderSizePixel = 0, Parent = parent }, { corner(SW_H) })
	local g = grad(win, sw, 0)
	local offFill = new("Frame", { Size = UDim2.fromScale(1, 1), BorderSizePixel = 0, ZIndex = sw.ZIndex, Parent = sw }, { corner(SW_H) })
	bind(win, offFill, "BackgroundColor3", "off")
	local glow = new("UIStroke", { Thickness = 3, Transparency = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Parent = sw })
	bind(win, glow, "Color", "accent")
	local knob = new("Frame", { AnchorPoint = Vector2.new(.5, .5), Position = UDim2.new(0, SW_H / 2, .5, 0), Size = UDim2.fromOffset(KNOB, KNOB), BorderSizePixel = 0, ZIndex = sw.ZIndex + 1, Parent = sw }, { corner(KNOB) })
	local function knobColor() return getState() and WHITE or T.sub end
	bind(win, knob, "BackgroundColor3", knobColor)
	local function set(v, animate)
		local x = v and (SW_W - SW_H / 2) or SW_H / 2
		local ot, gt = v and 1 or 0, v and .82 or 1
		if animate then
			tween(offFill, .2, { BackgroundTransparency = ot }, Enum.EasingStyle.Sine)
			tween(glow, .25, { Transparency = gt }, Enum.EasingStyle.Sine)
			tween(knob, .24, { BackgroundColor3 = knobColor(), Position = UDim2.new(0, x, .5, 0) }, Enum.EasingStyle.Quart)
		else
			offFill.BackgroundTransparency = ot; glow.Transparency = gt; knob.BackgroundColor3 = knobColor()
			knob.Position = UDim2.new(0, x, .5, 0)
		end
	end
	return sw, set, g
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

-- a settings row: a flat line with a soft hover. In a panel it is tracked for search / sections; in a module's settings it is not.
local function row(tab, name, minH, fixed)
	local win = tab.win
	local compact = tab.inModule == true
	local f = new("Frame", {
		Size = UDim2.new(1, 0, 0, math.max((minH or 44) - 14, 30)), AutomaticSize = fixed and Enum.AutomaticSize.None or Enum.AutomaticSize.Y,
		BackgroundTransparency = 1, BorderSizePixel = 0, Parent = tab.page,
	}, { corner(6) })
	bind(win, f, "BackgroundColor3", "hover")
	f.MouseEnter:Connect(function() tween(f, .12, { BackgroundTransparency = .55 }) end)
	f.MouseLeave:Connect(function() tween(f, .15, { BackgroundTransparency = 1 }) end)
	if not compact then track(tab, f, name) end
	return f, nil, compact
end

-- the name on the left of a row; rightRoom = space kept free for the control on the right
local function rowLabel(win, f, str, rightRoom, compact)
	local l = text(win, str, 12, compact and "sub" or "text")
	l.Position = UDim2.fromOffset(8, 7); l.Size = UDim2.new(1, -(rightRoom + 16), 0, 0); l.AutomaticSize = Enum.AutomaticSize.Y; l.Parent = f
	new("UISizeConstraint", { MinSize = Vector2.new(0, 16), Parent = l })
	pad(0, 0, 0, 7).Parent = l
	return l
end

return {
	T = T, WHITE = WHITE, BLACK = BLACK, tween = tween, new = new, corner = corner, pad = pad, guiParent = guiParent,
	bind = bind, mkStroke = mkStroke, text = text, grad = grad, makeSwitch = makeSwitch, register = register, colorHex = colorHex, hexColor = hexColor,
	row = row, rowLabel = rowLabel, track = track,
}
