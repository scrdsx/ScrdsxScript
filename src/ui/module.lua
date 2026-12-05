-- UI module tile (v8 "Carbon"): a squared tile in a two-column grid: a status square, the name, a status line, a settings button and
-- the switch. Settings open in the window's drawer (slides in from the right), not inside the tile.
local Sfx = __import("core/sfx")
local Icons = __import("core/icons")
local B = __import("ui/base")
local T = B.T
local tween, new, corner, pad, bind, mkStroke, text, makeSwitch = B.tween, B.new, B.corner, B.pad, B.bind, B.mkStroke, B.text, B.makeSwitch
local register = B.register

return function(M)
	-- local m = tab:Module({ Name = "Suspension", Default = false, Callback = function(on) end })
	-- m:Slider({...}) / m:Toggle({...}) / m:Keybind({...}) / m:Button({...}) / m:Label({...}) / m:Choice({...}) add settings to it.
	-- Click the tile to switch it on / off; click the settings button (or right-click the tile) to open its settings.
	local function gridFor(tab)
		if tab.grid and tab.grid.Parent then return tab.grid end
		local win = tab.win
		tab.group = nil -- rows after this grid start a new group below it
		local g = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, Parent = tab.page })
		local cols = {}
		for i = 1, 2 do
			local c = new("Frame", { Position = UDim2.new((i - 1) * .5, i == 2 and 5 or 0, 0, 0), Size = UDim2.new(.5, -5, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, Parent = g })
			new("UIListLayout", { Padding = UDim.new(0, 10), SortOrder = Enum.SortOrder.LayoutOrder, Parent = c })
			cols[i] = { frame = c, n = 0 }
		end
		tab.grid, tab.gridCols = g, cols
		table.insert(win.rows, { frame = g, name = "\0grid", tab = tab.realTab or tab, keep = true })
		return g
	end

	function M:Module(o)
		local win = self.win
		local realTab = self.realTab or self
		realTab.modCount = realTab.modCount + 1
		gridFor(self)
		local cols = self.gridCols
		local col = cols[1].n <= cols[2].n and cols[1] or cols[2]
		col.n = col.n + 1

		local state, count = false, 0
		local obj = {}
		local tile = new("Frame", { Size = UDim2.new(1, 0, 0, 62), BorderSizePixel = 0, LayoutOrder = col.n, Parent = col.frame }, { corner(8) })
		local tstroke = new("UIStroke", { Thickness = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Parent = tile })
		bind(win, tile, "BackgroundColor3", function() return state and T.accentDim or T.panel end)
		bind(win, tstroke, "Color", function() return state and T.strokeOn or T.stroke end)

		local dot = new("Frame", { AnchorPoint = Vector2.new(0, .5), Position = UDim2.new(0, 16, 0, 21), Size = UDim2.fromOffset(6, 6), BorderSizePixel = 0, Parent = tile }, { corner(2) })
		bind(win, dot, "BackgroundColor3", function() return state and T.accent or T.off end)
		local nameL = text(win, o.Name, 14, "text", T.semi); nameL.Position = UDim2.fromOffset(30, 12); nameL.Size = UDim2.new(1, -124, 0, 18); nameL.TextWrapped = false; nameL.TextTruncate = Enum.TextTruncate.AtEnd; nameL.Parent = tile
		bind(win, nameL, "TextColor3", function() return state and T.text or T.sub end)
		local statL = text(win, "", 11, "dim", T.mono); statL.Position = UDim2.fromOffset(30, 33); statL.Size = UDim2.new(1, -124, 0, 14); statL.TextWrapped = false; statL.TextTruncate = Enum.TextTruncate.AtEnd; statL.Parent = tile
		bind(win, statL, "TextColor3", function() return state and T.accent or T.dim end)
		local _, setSwitch = makeSwitch(win, tile, Vector2.new(1, .5), UDim2.new(1, -14, .5, 0), function() return state end)

		-- settings live in the drawer: one frame per module, shown while it is the open one
		local inner = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, Visible = false, Parent = win.drawerScroll })
		new("UIListLayout", { Padding = UDim.new(0, 2), SortOrder = Enum.SortOrder.LayoutOrder, Parent = inner })

		local function status()
			local s = state and "ACTIVE" or "OFF"
			if count > 0 then s = s .. "  ·  " .. count .. (count == 1 and " setting" or " settings") end
			return s
		end
		local function paint(animate)
			local bg, st = state and T.accentDim or T.panel, state and T.strokeOn or T.stroke
			local nc, sc, dc = state and T.text or T.sub, state and T.accent or T.dim, state and T.accent or T.off
			if animate then
				tween(tile, .2, { BackgroundColor3 = bg }); tween(tstroke, .2, { Color = st }); tween(dot, .2, { BackgroundColor3 = dc })
				tween(nameL, .2, { TextColor3 = nc }); tween(statL, .2, { TextColor3 = sc })
			else
				tile.BackgroundColor3 = bg; tstroke.Color = st; dot.BackgroundColor3 = dc; nameL.TextColor3 = nc; statL.TextColor3 = sc
			end
			statL.Text = status()
		end
		local mod
		local function apply(v, silent)
			local changed = v ~= state
			state = v
			setSwitch(v, not silent); paint(not silent)
			if changed then
				realTab.onCount = math.max(0, realTab.onCount + (v and 1 or -1))
				realTab.refreshBadge()
				win:_refreshArray()
			end
			if win.drawerMod == mod then win:_drawerSync(not silent) end
			if not silent then
				Sfx.Play(v and "on" or "off")
				if o.Callback then task.spawn(o.Callback, v) end
			end
		end
		function obj:Set(v, silent) apply(v, silent) end
		function obj:Get() return state end
		obj.frame = tile

		-- settings button, left of the switch (only when the module has settings)
		local gear = new("TextButton", { AnchorPoint = Vector2.new(1, .5), Position = UDim2.new(1, -58, .5, 0), Size = UDim2.fromOffset(28, 28), BackgroundTransparency = 1, BorderSizePixel = 0, AutoButtonColor = false, Text = "", Visible = false, ZIndex = 3, Parent = tile }, { corner(6) })
		bind(win, gear, "BackgroundColor3", "hover")
		local gIco = Icons.Make(gear, 17, 14, UDim2.fromScale(.5, .5))
		local gEl, gProp
		if gIco then
			gIco.AnchorPoint = Vector2.new(.5, .5); gIco.ZIndex = 4; bind(win, gIco, "ImageColor3", "dim"); gEl, gProp = gIco, "ImageColor3"
		else
			local g = text(win, "•••", 10, "dim", T.bold, Enum.TextXAlignment.Center); g.Size = UDim2.fromScale(1, 1); g.TextWrapped = false; g.ZIndex = 4; g.Parent = gear; gEl, gProp = g, "TextColor3"
		end

		local function setOpen(v)
			if count == 0 then v = false end
			if v then win:_openDrawer(mod) elseif win.drawerMod == mod then win:_closeDrawer() end
		end
		mod = {
			name = o.Name, get = function() return state end, apply = function(v) apply(v) end, status = status, inner = inner,
			onClose = function() end, setOpen = setOpen, hidden = o.Hidden == true,
		}
		function obj:SetOpen(v) setOpen(v) end
		gear.MouseButton1Click:Connect(function() Sfx.Play("click", .5); setOpen(true) end)
		gear.MouseEnter:Connect(function() tween(gear, .12, { BackgroundTransparency = 0 }); tween(gEl, .12, { [gProp] = T.text }) end)
		gear.MouseLeave:Connect(function() tween(gear, .15, { BackgroundTransparency = 1 }); tween(gEl, .15, { [gProp] = T.dim }) end)

		local hit = new("TextButton", { Size = UDim2.new(1, -96, 1, 0), BackgroundTransparency = 1, Text = "", AutoButtonColor = false, Parent = tile })
		local swHit = new("TextButton", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(1, 0), Size = UDim2.new(0, 52, 1, 0), BackgroundTransparency = 1, Text = "", AutoButtonColor = false, Parent = tile })
		hit.MouseButton1Click:Connect(function() apply(not state) end)
		swHit.MouseButton1Click:Connect(function() apply(not state) end)
		hit.MouseButton2Click:Connect(function() setOpen(true) end)
		hit.MouseEnter:Connect(function() if not state then tween(tile, .12, { BackgroundColor3 = T.elem }) end end)
		hit.MouseLeave:Connect(function() tween(tile, .15, { BackgroundColor3 = state and T.accentDim or T.panel }) end)

		local sub = { page = inner, win = win, realTab = realTab, modName = o.Name, inModule = true }
		setmetatable(sub, { __index = M })
		local ent = { frame = tile, name = o.Name:lower(), tab = realTab }
		table.insert(win.rows, ent)
		table.insert(win.modules, mod)
		for _, k in ipairs({ "Toggle", "Slider", "Keybind", "Button", "Label", "TextBox", "ColorPicker", "Choice", "Section" }) do
			obj[k] = function(_, opts)
				if k ~= "Section" then
					count = count + 1
					gear.Visible = true; statL.Text = status()
					if opts and opts.Name then ent.name = ent.name .. " " .. tostring(opts.Name):lower() end
				end
				return M[k](sub, opts)
			end
		end
		apply(o.Default == true, true)
		register({ win = win, realTab = realTab }, o, "toggle", obj)
		return obj
	end
end
