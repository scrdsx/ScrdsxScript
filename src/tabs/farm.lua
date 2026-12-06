-- Autofarm tab: the robbery farm (jeweler safes, bank, club, park under the map) and its route overlay.
local UIS = game:GetService("UserInputService")
local Farm = __import("farm/farm")
local O = __import("farm/overlay")

return function(ctx)
	local win, safe = ctx.win, ctx.safe
	local tFarm = win:Tab("Autofarm", { Section = "Game", Icon = 6 })

	-- ONE module: switch it on and the farm walks to your car, gets in and does everything; switch it off to stop
	local mRob
	mRob = tFarm:Module({ Name = "Autofarm", Default = false, Desc = "Robs the jeweler, bank and club, sells the gold, buys bombs, parks under the map, hops servers.",
		Callback = function(on)
			if on then
				if not Farm.Running then
					Farm.Start()
					task.defer(function() if not Farm.Running then mRob:Set(false, true) end end)
				end
			elseif Farm.Running then
				Farm.Stop()
			end
		end })
	local lStatus = mRob:Label({ Name = "Status", Value = Farm.Info })
	local lKnown = mRob:Label({ Name = "Remotes", Value = "" })
	local startKey = mRob:Keybind({ Name = "Start key", Default = Enum.KeyCode.F6 })
	local stopKey = mRob:Keybind({ Name = "Stop key", Default = Enum.KeyCode.Semicolon })
	mRob:Button({ Name = "Rescue my car (stuck / under the map)", NoSave = true, Callback = function() Farm.Rescue() end })
	mRob:Toggle({ Name = "Jeweler storage safe", Default = Farm.Storage, Callback = function(v) Farm.Storage = v end })
	mRob:Toggle({ Name = "Jeweler office safe", Default = Farm.Office, Callback = function(v) Farm.Office = v end })
	mRob:Toggle({ Name = "Bank vault", Default = Farm.Bank, Callback = function(v) Farm.Bank = v end })
	mRob:Toggle({ Name = "Club safe", Default = Farm.Club, Callback = function(v) Farm.Club = v end })
	mRob:Toggle({ Name = "Cash registers after the main three (before hiding)", Default = Farm.Registers, Callback = function(v) Farm.Registers = v end })
	mRob:Toggle({ Name = "Buy missing bombs at a dealer first", Default = Farm.BuyBombs, Callback = function(v) Farm.BuyBombs = v end })
	mRob:Toggle({ Name = "Sell gold at a dealer after each robbery", Default = Farm.Sell, Callback = function(v) Farm.Sell = v end })
	mRob:Toggle({ Name = "Experimental: travel as the body, no car", Default = Farm.Tween, Callback = function(v) Farm.Tween = v end })
	mRob:Toggle({ Name = "Wooden log character walks the route", Default = Farm.Sahur, Callback = function(v) Farm.Sahur = v end })
	mRob:Toggle({ Name = "RISKY: sink into the floor except for breaking (got me killed)", Default = Farm.Hide, Callback = function(v) Farm.Hide = v end })
	mRob:Toggle({ Name = "Park under the map at the end", Default = Farm.Park, Callback = function(v) Farm.Park = v end })
	mRob:Toggle({ Name = "Server hop when nothing is open and you are not wanted", Default = Farm.Hop, Callback = function(v) Farm.Hop = v end })
	mRob:Toggle({ Name = "Repeat runs", Default = Farm.Repeat, Callback = function(v) Farm.Repeat = v end })
	mRob:Slider({ Name = "Wait between runs", Min = 2, Max = 40, Step = 1, Default = Farm.RepeatWait, Suffix = " min", Callback = function(v) Farm.RepeatWait = v end })
	mRob:Slider({ Name = "Minimum climb", Min = 100, Max = 2000, Step = 25, Default = Farm.Lift, Suffix = " st", Callback = function(v) Farm.Lift = v end })
	mRob:Slider({ Name = "Climb per stud of trip", Min = 0.3, Max = 1.5, Step = 0.05, Default = Farm.Climb, Callback = function(v) Farm.Climb = v end })
	mRob:Slider({ Name = "Climb step (every 0.1 s)", Min = 100, Max = 1000, Step = 25, Default = Farm.Step, Suffix = " st", Callback = function(v) Farm.Step = v end })
	mRob:Slider({ Name = "Speed on foot (routes)", Min = 16, Max = 90, Step = 1, Default = Farm.FootSpeed, Suffix = " st/s", Callback = function(v) Farm.FootSpeed = v end })
	mRob:Toggle({ Name = "Step list (top right)", Default = true, Callback = function(v) O.SetVisible(v) end })
	mRob:Toggle({ Name = "Route lines, tracer and target pillar", Default = true, Callback = function(v) O.Route = v; if not v then O.Clear() end end })
	mRob:ColorPicker({ Name = "Route colour", Default = O.Color, Callback = function(c) O.Color = c end })
	mRob:ColorPicker({ Name = "Next step colour", Default = O.Next, Callback = function(c) O.Next = c end })
	mRob:Button({ Name = "Read interact ids from the game now", NoSave = true, Callback = function() Farm.Relearn() end })

	Farm.Notify = function(m, kind) win:Notify(m, 4, kind) end
	Farm.Changed = function()
		lStatus:Set(Farm.Info)
		pcall(function() mRob:Set(Farm.Running and true or false, true) end)
	end
	safe("farm", Farm.Init)

	table.insert(win.conns, UIS.InputBegan:Connect(function(i)
		if i.UserInputType ~= Enum.UserInputType.Keyboard or UIS:GetFocusedTextBox() then return end
		if startKey:IsListening() or stopKey:IsListening() then return end
		if i.KeyCode == stopKey:Get() and Farm.Running then Farm.Stop(); win:Notify("Autofarm stopped", 2)
		elseif i.KeyCode == startKey:Get() and not Farm.Running then Farm.Start() end
	end))

	task.spawn(function()
		while ctx.alive() do
			pcall(function() lKnown:Set(Farm.Known()) end)
			task.wait(2)
		end
	end)
end
