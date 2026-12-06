-- UI module card (dashboard): one card per module in the page's grid.
--   title (top left), a three-dot settings button (top right, faint until hovered), a two-line muted description, the switch at the
--   bottom left. On: the card warms toward the accent, a thin accent bar grows on its left edge and a hairline lights up along the
--   bottom. Hover lifts the card a pixel and a half.
-- Left click toggles; right click or the dots open its settings in the window's side pane.
-- A name like "Chams (glowing outlines through walls)" shows as the title "Chams" with the bracket as its description; the full
-- name stays the config key, so saved settings keep working.
local Sfx = __import("core/sfx")
local B = __import("ui/base")
local T = B.T
local tween, new, corner, bind, text, makeSwitch = B.tween, B.new, B.corner, B.bind, B.text, B.makeSwitch
local register = B.register
local WHITE = B.WHITE

-- descriptions for modules whose name does not carry one
local DESC = {
	["Camlock"] = "Locks your camera onto the closest target while the key is held.",
	["Triggerbot"] = "Fires by itself the moment your crosshair is on a valid target.",
	["Custom crosshair"] = "Draws your own crosshair in the middle of the screen.",
	["Inf Stamina"] = "Keeps your stamina full, so you can sprint forever.",
	["Server hop"] = "Jump to another server of this game in one click.",
	["Quick loot"] = "Picks up money and items around you faster.",
	["Radar Farm"] = "Farms speed-camera radar payouts as police.",
	["Shader look"] = "Colour grading, bloom and sun rays for a cleaner picture.",
	["Field of view"] = "Sets a wider or narrower camera field of view.",
	["Hold to zoom"] = "Zoom the camera in while a key is held.",
	["Info bar"] = "A small bar with FPS, ping and the time.",
	["Anti AFK"] = "Stops the game kicking you for being idle.",
	["Quick repair"] = "Repair and refuel your car from the menu.",
	["Suspension"] = "Changes your car's ride height and stiffness.",
	["Maybach suspension"] = "Soft, floaty luxury-car suspension.",
	["Anti Crash Damage"] = "Your car takes no damage from crashes.",
	["Speed"] = "More engine power and a higher top speed.",
	["Anti Flat Tires"] = "Spikes and blockades cannot flatten your tyres.",
	["Vehicle Fly"] = "Fly your car with the movement keys.",
	["Auto Drive"] = "Drives your car to a waypoint on its own.",
	["Player ESP"] = "Boxes, name plates, health and tracers on every player.",
}

return function(M)
	-- local m = tab:Module({ Name = "Suspension", Default = false, Desc = "optional", Callback = function(on) end })
	-- m:Slider({...}) / m:Toggle({...}) / m:Keybind({...}) / m:Button({...}) / m:Label({...}) / m:Choice({...}) add settings to it.
	function M:Module(o)
		local win = self.win
		local realTab = self.realTab or self
		realTab.modCount = realTab.modCount + 1

		local title, inParens = o.Name:match("^(.-)%s*%((.+)%)%s*$")
		if not title or title == "" then title, inParens = o.Name, nil end
		local desc = o.Desc or (inParens and (inParens:sub(1, 1):upper() .. inParens:sub(2) .. ".")) or DESC[o.Name]
		local state, count = false, 0
		local settingNames = {}
		local obj = {}

		-- card: a transparent grid cell holding the face (the face is what lifts on hover)
		local cell = new("Frame", { BackgroundTransparency = 1, Parent = win:_gridFor(realTab) })
		local face = new("TextButton", { Size = UDim2.fromScale(1, 1), BorderSizePixel = 0, AutoButtonColor = false, Text = "", Parent = cell }, { corner(12) })
		bind(win, face, "BackgroundColor3", function() return state and T.panel:Lerp(T.accent, .1) or T.panel end)
		local fst = new("UIStroke", { Color = WHITE, Transparency = .915, Thickness = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border, Parent = face })
		local nameL = text(win, title, 14, "text", T.bold); nameL.Position = UDim2.fromOffset(14, 12); nameL.Size = UDim2.new(1, -52, 0, 18); nameL.TextWrapped = false; nameL.TextTruncate = Enum.TextTruncate.AtEnd; nameL.Parent = face
		bind(win, nameL, "TextColor3", function() return state and T.text:Lerp(T.accent, .16) or T.text end)
		local descL = text(win, desc or "", 12, "sub"); descL.Position = UDim2.fromOffset(14, 34); descL.Size = UDim2.new(1, -28, 0, 30); descL.TextYAlignment = Enum.TextYAlignment.Top
		descL.TextTruncate = Enum.TextTruncate.AtEnd; descL.LineHeight = 1.05; descL.Parent = face
		-- three dots = settings
		local dots = new("TextButton", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -8, 0, 8), Size = UDim2.fromOffset(28, 24), BackgroundColor3 = WHITE, BackgroundTransparency = 1, AutoButtonColor = false, Text = "", Parent = face }, { corner(8) })
		local dotF = {}
		for i = -1, 1 do
			dotF[#dotF + 1] = new("Frame", { AnchorPoint = Vector2.new(.5, .5), Position = UDim2.new(.5, i * 5, .5, 0), Size = UDim2.fromOffset(3, 3), BackgroundColor3 = WHITE, BackgroundTransparency = .7, BorderSizePixel = 0, Parent = dots }, { corner(2) })
		end
		local _, setSwitch = makeSwitch(win, face, Vector2.new(0, 1), UDim2.new(0, 14, 1, -11), function() return state end)
		-- settings count, bottom right (only when there are settings)
		local cntL = text(win, "", 11, "dim", T.font, Enum.TextXAlignment.Right); cntL.AnchorPoint = Vector2.new(1, 1); cntL.Position = UDim2.new(1, -14, 1, -11); cntL.Size = UDim2.fromOffset(90, 18); cntL.TextWrapped = false; cntL.Parent = face
		-- on: accent bar on the left edge, a fading hairline along the bottom
		local bar = new("Frame", { AnchorPoint = Vector2.new(0, .5), Position = UDim2.new(0, 0, .5, 0), Size = UDim2.fromOffset(3, 0), BorderSizePixel = 0, Parent = face }, { corner(2) })
		bind(win, bar, "BackgroundColor3", "accent")
		local line = new("Frame", { AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 14, 1, 0), Size = UDim2.new(1, -28, 0, 1), BackgroundColor3 = WHITE, BackgroundTransparency = 1, BorderSizePixel = 0, Parent = face })
		new("UIGradient", { Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, .2), NumberSequenceKeypoint.new(.6, .7), NumberSequenceKeypoint.new(1, 1) }), Parent = line })
		bind(win, line, "BackgroundColor3", "accent")

		local open, hovering = false, false
		local function paintStroke()
			tween(fst, .15, { Color = open and T.accent or WHITE, Transparency = open and .45 or (hovering and .86 or .915) })
		end
		local function paint(animate)
			local p1 = { BackgroundColor3 = state and T.panel:Lerp(T.accent, .1) or T.panel }
			local p2 = { Size = UDim2.new(0, 3, 1, state and -30 or -96) }
			local p3 = { BackgroundTransparency = state and 0 or 1 }
			local p4 = { TextColor3 = state and T.text:Lerp(T.accent, .16) or T.text }
			if animate then
				tween(face, .25, p1); tween(bar, .3, p2, Enum.EasingStyle.Quart); tween(line, .3, p3); tween(nameL, .2, p4)
			else
				face.BackgroundColor3 = p1.BackgroundColor3; bar.Size = p2.Size; line.BackgroundTransparency = p3.BackgroundTransparency; nameL.TextColor3 = p4.TextColor3
			end
			setSwitch(state, animate)
		end

		local mod
		local function apply(v, silent)
			local changed = v ~= state
			state = v
			paint(not silent)
			if changed then
				realTab.onCount = math.max(0, realTab.onCount + (v and 1 or -1))
				realTab.refreshBadge()
				if mod then win:_modChanged(mod) end
			end
			if not silent then
				Sfx.Play(v and "on" or "off")
				if changed and win.moduleToasts and not o.Hidden then win:Toast(title, v and "Enabled" or "Disabled", v and "on" or "off", 1.8) end
				if o.Callback then task.spawn(o.Callback, v) end
			end
		end
		function obj:Set(v, silent) apply(v, silent) end
		function obj:Get() return state end
		obj.frame = cell

		-- the settings live in the window's pane, one frame per module (shown while it is the open one)
		local inner = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, Visible = false, Parent = win.paneHost })
		new("UIListLayout", { Padding = UDim.new(0, 0), SortOrder = Enum.SortOrder.LayoutOrder, Parent = inner })

		mod = {
			name = o.Name, title = title, desc = desc, tab = realTab, inner = inner, hidden = o.Hidden == true,
			get = function() return state end, set = function(v) apply(v) end, count = function() return count end,
		}
		mod.setOpen = function(v) if v then win:OpenPanel(mod) elseif win.paneMod == mod then win:ClosePanel() end end
		mod.markOpen = function(v) open = v; paintStroke() end
		function obj:SetOpen(v) mod.setOpen(v) end
		table.insert(win.modules, mod)

		local function openPane()
			Sfx.Play("click", .5)
			if win.paneMod == mod then win:ClosePanel() else win:OpenPanel(mod) end
		end
		face.MouseButton1Click:Connect(function() apply(not state) end)
		face.MouseButton2Click:Connect(openPane)
		dots.MouseButton1Click:Connect(openPane)
		face.MouseEnter:Connect(function()
			hovering = true
			tween(face, .15, { Position = UDim2.fromOffset(0, -1.5) }); paintStroke()
			for _, d in ipairs(dotF) do tween(d, .15, { BackgroundTransparency = .25 }) end
		end)
		face.MouseLeave:Connect(function()
			hovering = false
			tween(face, .18, { Position = UDim2.fromOffset(0, 0) }); paintStroke()
			for _, d in ipairs(dotF) do tween(d, .18, { BackgroundTransparency = .7 }) end
		end)
		dots.MouseEnter:Connect(function() tween(dots, .12, { BackgroundTransparency = .92 }) end)
		dots.MouseLeave:Connect(function() tween(dots, .15, { BackgroundTransparency = 1 }) end)

		local sub = { page = inner, win = win, realTab = realTab, modName = o.Name, inModule = true }
		setmetatable(sub, { __index = M })
		B.track(self, cell, o.Name .. " " .. title .. " " .. (desc or ""))
		local ent
		for _, r in ipairs(win.rows) do if r.frame == cell then ent = r; break end end
		for _, k in ipairs({ "Toggle", "Slider", "Keybind", "Button", "Label", "TextBox", "ColorPicker", "Choice", "Section", "LogBox" }) do
			obj[k] = function(_, opts)
				if k ~= "Section" then
					count = count + 1
					cntL.Text = count .. (count == 1 and " setting" or " settings")
					if opts and opts.Name then
						if ent then ent.name = ent.name .. " " .. tostring(opts.Name):lower() end
						if not desc and #settingNames < 4 then
							settingNames[#settingNames + 1] = tostring(opts.Name):gsub("%s*%(.*%)", "")
							descL.Text = table.concat(settingNames, "  ·  ")
						end
					end
				end
				return M[k](sub, opts)
			end
		end
		apply(o.Default == true, true)
		register({ win = win, realTab = realTab }, o, "toggle", obj)
		return obj
	end
end
