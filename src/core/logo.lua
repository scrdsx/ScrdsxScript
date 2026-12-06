-- The Feyzi mark (192x192 PNG, embedded; tools/gen_feyzi_art.py). Logo.Get() writes it to the workspace once and returns an asset id for ImageLabels (nil when the executor cannot).
local Logo = {}
local DATA = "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"
local path = "ScrdsxScript/logo_feyzi2.png"
local cached

local function decode(s)
	local chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
	local map = {}
	for i = 1, #chars do map[chars:sub(i, i)] = i - 1 end
	local out, buf, bits = {}, 0, 0
	for i = 1, #s do
		local v = map[s:sub(i, i)]
		if v then
			buf = buf * 64 + v
			bits = bits + 6
			if bits >= 8 then
				bits = bits - 8
				local byte = math.floor(buf / 2 ^ bits)
				out[#out + 1] = string.char(byte)
				buf = buf - byte * 2 ^ bits
			end
		end
	end
	return table.concat(out)
end

function Logo.Get()
	if cached ~= nil then return cached or nil end
	cached = false
	pcall(function()
		if not (writefile and getcustomasset) then return end
		pcall(function() if makefolder then makefolder("ScrdsxScript") end end)
		if not (isfile and isfile(path)) then writefile(path, decode(DATA)) end
		cached = getcustomasset(path)
	end)
	return cached or nil
end

-- puts the Feyzi mark (or a gradient "F" badge when images are not available) into parent
function Logo.Make(parent, size, pos)
	local id = Logo.Get()
	local el
	if id then
		el = Instance.new("ImageLabel")
		el.BackgroundTransparency = 1
		el.Image = id
		el.ScaleType = Enum.ScaleType.Fit
	else
		el = Instance.new("TextLabel")
		el.BackgroundTransparency = 1; el.Text = "F"; el.TextColor3 = Color3.new(1, 1, 1)
		el.Font = Enum.Font.BuilderSansExtraBold; el.TextSize = math.floor(size * 0.95)
	end
	el.Size = UDim2.fromOffset(size, size)
	if pos then el.Position = pos end
	el.Parent = parent
	return el
end

return Logo
