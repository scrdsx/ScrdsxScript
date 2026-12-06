-- UI module row (Feyzi): one line in a panel. Off: grey name. On: the name turns white, a gradient bar lights up on the left and a
-- soft pink -> orange wash fades in behind the row. Click toggles; right-click (or the arrow) folds its settings open underneath.
local Sfx = __import("core/sfx")
local B = __import("ui/base")
local T = B.T
local tween, new, corner, pad, bind, text, grad = B.tween, B.new, B.corner, B.pad, B.bind, B.text, B.grad
local register = B.register
local WHITE = B.WHITE

return function(M)
	-- local m = tab:Module({ Name = "Suspension", Default = false, Callback = function(on) end })
	-- m:Slider({...}) / m:Toggle({...}) / m:Keybind({...}) / m:Button({...}) / m:Label({...}) / m:Choice({...}) add settings to it.
	local WASH = NumberSequence.new({ NumberSequenceKeypoint.new(0, .72), NumberSequenceKeypoint.new(.7, .94), NumberSequenceKeypoint.new(1, 1) })
	function M:Module(o)
		local win = self.win
		local realTab = self.realTab or self
		realTab.modCount = realTab.modCount + 1

		local state, count, open = false, 0, false
		local obj = {}
		local box = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, Parent = self.page }, { corner(8) })
		bind(win, box, "BackgroundColor3", "elem")
		new("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Parent = box })

		local head = new("TextButton", { Size = UDim2.new(1, 0, 0, 32), BackgroundColor3 = WHITE, BackgroundTransparency = 1, AutoButtonColor = false, Text = "", LayoutOrder = 1, Parent = box }, { corner(8) })
		local wash = grad(win, head, 0, WASH)
		local hov = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, BorderSizePixel = 0, Parent = head }, { corner(8) })
		bind(win, hov, "BackgroundColor3", "hover")
		local bar = new("Frame", { AnchorPoint = Vector2.new(0, .5), Position = UDim2.new(0, 0, .5, 0), Size = UDim2.fromOffset(3, 0), BackgroundColor3 = WHITE, BorderSizePixel = 0, ZIndex = 2, Parent = head }, { corner(2) })
		grad(win, bar, 90)
		local nameL = text(win, o.Name, 13, "sub", T.semi); nameL.Position = UDim2.fromOffset(12, 0); nameL.Size = UDim2.new(1, -40, 1, 0); nameL.TextWrapped = false; nameL.TextTruncate = Enum.TextTruncate.AtEnd; nameL.ZIndex = 2; nameL.Parent = head
		bind(win, nameL, "TextColor3", function() return state and T.text or T.sub end)
		local arrow = text(win, "›", 15, "dim", T.bold, Enum.TextXAlignment.Center); arrow.AnchorPoint = Vector2.new(1, .5); arrow.Position = UDim2.new(1, -4, .5, -1); arrow.Size = UDim2.fromOffset(24, 24); arrow.TextWrapped = false; arrow.ZIndex = 3; arrow.Visible = false; arrow.Parent = head

		local body = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, Visible = false, LayoutOrder = 2, Parent = box }, { pad(4, 2, 2, 6) })
		local inner = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, Parent = body })
		new("UIListLayout", { Padding = UDim.new(0, 1), SortOrder = Enum.SortOrder.LayoutOrder, Parent = inner })
		local guide = new("Frame", { Position = UDim2.fromOffset(-1, 2), Size = UDim2.new(0, 1, 1, -4), BorderSizePixel = 0, Parent = body })
		bind(win, guide, "BackgroundColor3", "off")

		local function paint(animate)
			local ht, bh = state and 0 or 1, state and 18 or 0
			if animate then
				tween(head, .25, { BackgroundTransparency = ht }); tween(bar, .3, { Size = UDim2.fromOffset(3, bh) }, Enum.EasingStyle.Quart)
				tween(nameL, .2, { TextColor3 = state and T.text or T.sub })
			else
				head.BackgroundTransparency = ht; bar.Size = UDim2.fromOffset(3, bh); nameL.TextColor3 = state and T.text or T.sub
			end
		end
		local function apply(v, silent)
			local changed = v ~= state
			state = v
			paint(not silent)
			if changed then
				realTab.onCount = math.max(0, realTab.onCount + (v and 1 or -1))
				realTab.refreshBadge()
				win:_refreshArray()
			end
			if not silent then
				Sfx.Play(v and "on" or "off")
				if o.Callback then task.spawn(o.Callback, v) end
			end
		end
		function obj:Set(v, silent) apply(v, silent) end
		function obj:Get() return state end
		obj.frame = box

		local function setOpen(v)
			if count == 0 then v = false end
			open = v
			body.Visible = v
			tween(box, .2, { BackgroundTransparency = v and .4 or 1 })
			tween(arrow, .2, { Rotation = v and 90 or 0, TextColor3 = v and T.accent or T.dim })
		end
		function obj:SetOpen(v) setOpen(v) end
		head.MouseButton1Click:Connect(function() apply(not state) end)
		head.MouseButton2Click:Connect(function() if count > 0 then Sfx.Play("click", .5); setOpen(not open) end end)
		local arrowHit = new("TextButton", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(1, 0), Size = UDim2.new(0, 30, 1, 0), BackgroundTransparency = 1, Text = "", ZIndex = 4, Visible = false, Parent = head })
		arrowHit.MouseButton1Click:Connect(function() Sfx.Play("click", .5); setOpen(not open) end)
		head.MouseEnter:Connect(function() tween(hov, .12, { BackgroundTransparency = .6 }) end)
		head.MouseLeave:Connect(function() tween(hov, .15, { BackgroundTransparency = 1 }) end)

		local sub = { page = inner, win = win, realTab = realTab, modName = o.Name, inModule = true }
		setmetatable(sub, { __index = M })
		local ent = { frame = box, name = o.Name:lower(), tab = realTab }
		B.track(self, box, o.Name)
		for i, r in ipairs(win.rows) do if r.frame == box then ent = r; break end end
		local mod = { name = o.Name, get = function() return state end, setOpen = setOpen, hidden = o.Hidden == true }
		table.insert(win.modules, mod)
		for _, k in ipairs({ "Toggle", "Slider", "Keybind", "Button", "Label", "TextBox", "ColorPicker", "Choice", "Section", "LogBox" }) do
			obj[k] = function(_, opts)
				if k ~= "Section" then
					count = count + 1
					arrow.Visible = true; arrowHit.Visible = true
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
