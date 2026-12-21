--[[
	Toxic Hub | Luau | Roblox executor (client side) | single file, loadstring-ready (returns Hub)
	Animated dark-neon responsive GUI + Social API + Music + Spotify Connect + Supabase REST
	Needs (feature-detected): request/http_request, writefile/readfile/isfile/makefolder, getcustomasset,
	                          listfiles/delfile (for image auto-delete)
	Override CONFIG from outside:  getgenv().ToxicHubConfig = { SUPABASE_URL = "...", ... }  before loadstring
	UNSET on purpose: SOCIAL_LINKS
]]

local __TH = {}
--========================== 0. CONFIG ==========================
__TH.CONFIG = {
	SUPABASE_URL      = "https://ysliushmitzoyahakeow.supabase.co", -- base url; a trailing /rest/v1 is stripped automatically
	SUPABASE_ANON_KEY = "sb_publishable_GO_cBCqm82xZ3pSF5gU4pw_Ya8EDgPa", -- publishable/anon key only, never service_role
	USER_ID           = "",   -- "" -> tostring(LocalPlayer.UserId)
	CREATOR_NAME      = "",   -- "" -> LocalPlayer.DisplayName
	FOLDER            = "ToxicHub",
	OWN_WEIGHT        = 3,    -- autoplay: share of chance for my own songs
	EXTERNAL_WEIGHT   = 1,    -- autoplay: share of chance for public songs of others
	SOCIAL_LINKS      = { Discord = "", YouTube = "", TikTok = "" }, -- UNSET, https links
	HUB_TITLE         = "TOXIC HUB",
	TOGGLE_KEY        = Enum.KeyCode.RightControl,
	YT_CONVERTER_KEY   = "", -- optional api key for the mp3 converter servers
	SPOTIFY_BRIDGE_URL = "https://ysliushmitzoyahakeow.supabase.co/functions/v1/spotify-bridge", -- deployed Supabase Spotify bridge
}

--========================== 1. SERVICES / RE-RUN GUARD ==========================
__TH.Players            = game:GetService("Players")
__TH.RunService         = game:GetService("RunService")
__TH.TweenService       = game:GetService("TweenService")
__TH.UIS                = game:GetService("UserInputService")
__TH.HttpService        = game:GetService("HttpService")
__TH.SoundService       = game:GetService("SoundService")
__TH.MarketplaceService = game:GetService("MarketplaceService")

__TH.genv = (getgenv and getgenv()) or _G
if __TH.genv.__ToxicHub then pcall(function() __TH.genv.__ToxicHub:Destroy() end) end

if typeof(__TH.genv.ToxicHubConfig) == "table" then
	for k, v in pairs(__TH.genv.ToxicHubConfig) do
		if __TH.CONFIG[k] ~= nil and typeof(v) == typeof(__TH.CONFIG[k]) then __TH.CONFIG[k] = v end
	end
end

__TH.LP = __TH.Players.LocalPlayer
__TH.USER_ID = __TH.CONFIG.USER_ID ~= "" and __TH.CONFIG.USER_ID or tostring(__TH.LP.UserId)
__TH.CREATOR = __TH.CONFIG.CREATOR_NAME ~= "" and __TH.CONFIG.CREATOR_NAME or __TH.LP.DisplayName
__TH.isMobile = __TH.UIS.TouchEnabled and not __TH.UIS.KeyboardEnabled

--========================== 2. EXECUTOR CAPABILITIES ==========================
__TH.httpRequest = (syn and syn.request) or (http and http.request) or http_request or request or (fluxus and fluxus.request)
__TH.getAsset = getcustomasset or getsynasset
__TH.CAP = {
	request = __TH.httpRequest ~= nil,
	write   = (writefile ~= nil and readfile ~= nil and isfile ~= nil and makefolder ~= nil),
	asset   = __TH.getAsset ~= nil,
	delete  = (listfiles ~= nil and delfile ~= nil),
}

--========================== 3. HELPERS ==========================
__TH.Janitor = {}
function __TH.track(x) __TH.Janitor[#__TH.Janitor + 1] = x return x end
function __TH.cleanup()
	for i = #__TH.Janitor, 1, -1 do
		local x = __TH.Janitor[i]; __TH.Janitor[i] = nil
		local t = typeof(x)
		if t == "RBXScriptConnection" then pcall(function() x:Disconnect() end)
		elseif t == "Instance" then pcall(function() x:Destroy() end)
		elseif t == "function" then pcall(x) end
	end
end

function __TH.new(class, props, parent)
	local o = Instance.new(class)
	if props then for k, v in pairs(props) do o[k] = v end end
	if parent then o.Parent = parent end
	return o
end
function __TH.tw(o, t, p, style, dir)
	local tween = __TH.TweenService:Create(o, TweenInfo.new(t, style or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out), p)
	tween:Play()
	return tween
end
function __TH.warnf(...) warn("[ToxicHub]", ...) end

-- pure helpers (checkable without the game)
function __TH.urlEncode(s)
	return (tostring(s):gsub("[^%w%-_%.~]", function(c) return string.format("%%%02X", string.byte(c)) end))
end
function __TH.djb2(s)
	local h = 5381
	for i = 1, #s do h = (h * 33 + string.byte(s, i)) % 4294967296 end
	return string.format("%08x", h)
end
function __TH.formatTime(sec)
	sec = math.max(0, math.floor(sec or 0))
	return string.format("%d:%02d", math.floor(sec / 60), sec % 60)
end
function __TH.isUuid(s) return type(s) == "string" and #s >= 32 and #s <= 40 and s:match("^[%x%-]+$") ~= nil end
function __TH.guid() return __TH.HttpService:GenerateGUID(false):lower() end
function __TH.validHttps(u) return type(u) == "string" and u:match("^https://[^%s/]+[^%s]*$") ~= nil end
function __TH.normalizeCover(input)
	input = tostring(input or ""):gsub("^%s+", ""):gsub("%s+$", "")
	if input == "" then return "" end
	if #input > 1000 then return nil, "cover link too long" end
	if input:match("^https://[^%s/]+[^%s]*$") then return input end
	if input:match("^rbxassetid://%d+$") or input:match("^%d+$") then return input end
	return nil, "cover must be an https link or a Roblox image/decal id"
end
function __TH.songWeight(isOwn, ownCount, extCount)
	if isOwn then return ownCount > 0 and __TH.CONFIG.OWN_WEIGHT / ownCount or 0 end
	return extCount > 0 and __TH.CONFIG.EXTERNAL_WEIGHT / extCount or 0
end
function __TH.pickWeighted(items, weightOf, rand)
	local total, ws = 0, {}
	for i, it in ipairs(items) do local w = math.max(0, weightOf(it)); ws[i] = w; total = total + w end
	if total <= 0 then return nil end
	local r = rand() * total
	for i, w in ipairs(ws) do r = r - w; if r < 0 then return items[i] end end
	return items[#items]
end

--========================== 4. ICONS / THEME ==========================
-- ids copied from the Xexro bundle you provided
__TH.Icons = {
	["house"]="rbxassetid://98755624629571", ["globe"]="rbxassetid://114238209622913", ["search"]="rbxassetid://121018724060431",
	["shuffle"]="rbxassetid://132382786975101", ["repeat"]="rbxassetid://121886242955173", ["repeat-1"]="rbxassetid://130144534857095",
	["play"]="rbxassetid://135609604299893", ["pause"]="rbxassetid://74873705394436", ["skip-back"]="rbxassetid://70466132711334",
	["skip-forward"]="rbxassetid://124844823753990", ["heart"]="rbxassetid://116559368303288", ["x"]="rbxassetid://110786993356448",
	["minus"]="rbxassetid://118026365011536", ["chevron-up"]="rbxassetid://122444883127455", ["chevron-down"]="rbxassetid://134243273101015",
	["chevron-right"]="rbxassetid://92473583511724", ["plus"]="rbxassetid://111774323017047", ["upload"]="rbxassetid://138212042425501",
	["music"]="rbxassetid://113343203848535", ["music-2"]="rbxassetid://134397426600888", ["fingerprint"]="rbxassetid://112173305232811",
	["message-circle"]="rbxassetid://127255077587058", ["youtube"]="rbxassetid://123663668456341", ["link-2"]="rbxassetid://86072351557466",
	["gauge"]="rbxassetid://110273524101447", ["wifi"]="rbxassetid://104669375183960", ["map-pin"]="rbxassetid://84279202219901",
	["library"]="rbxassetid://114334671982047", ["trash"]="rbxassetid://106723740584310", ["volume-2"]="rbxassetid://89344380902620",
	["volume-1"]="rbxassetid://98514588731639", ["volume-x"]="rbxassetid://139252359189540", ["headphones"]="rbxassetid://118833729589183",
	["arrow-left"]="rbxassetid://102531941843733", ["user"]="rbxassetid://81589895647169", ["lock"]="rbxassetid://134724289526879",
	["sparkles"]="rbxassetid://138635884129147", ["check"]="rbxassetid://93898873302694", ["settings"]="rbxassetid://80758916183665",
}
__TH.C = {
	bg = Color3.fromRGB(8, 11, 19), panel = Color3.fromRGB(15, 21, 34), row = Color3.fromRGB(23, 32, 49),
	rowHover = Color3.fromRGB(37, 51, 76), crimson = Color3.fromRGB(120, 104, 255), crimsonDim = Color3.fromRGB(57, 54, 130),
	gold = Color3.fromRGB(91, 235, 218), text = Color3.fromRGB(239, 245, 255), sub = Color3.fromRGB(137, 153, 177),
	green = Color3.fromRGB(78, 235, 167), yellow = Color3.fromRGB(255, 207, 112), red = Color3.fromRGB(255, 103, 132),
}

function __TH.corner(o, r) return __TH.new("UICorner", { CornerRadius = UDim.new(0, r or 8) }, o) end
function __TH.stroke(o, color, th, tr)
	return __TH.new("UIStroke", { Color = color, Thickness = th or 1, Transparency = tr or 0, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, o)
end
function __TH.pad(o, l, t, r, b)
	return __TH.new("UIPadding", { PaddingLeft = UDim.new(0, l), PaddingTop = UDim.new(0, t or l), PaddingRight = UDim.new(0, r or l), PaddingBottom = UDim.new(0, b or t or l) }, o)
end
function __TH.listLayout(o, gap, dir, ha)
	return __TH.new("UIListLayout", { Padding = UDim.new(0, gap or 6), SortOrder = Enum.SortOrder.LayoutOrder,
		FillDirection = dir or Enum.FillDirection.Vertical, HorizontalAlignment = ha or Enum.HorizontalAlignment.Left }, o)
end
function __TH.label(parent, o)
	return __TH.new("TextLabel", {
		BackgroundTransparency = 1, Text = o.Text or "", TextSize = o.Size or 13,
		Font = o.Bold and Enum.Font.GothamBold or Enum.Font.Gotham, TextColor3 = o.Color or __TH.C.text,
		TextXAlignment = o.AlignX or Enum.TextXAlignment.Left, TextYAlignment = o.AlignY or Enum.TextYAlignment.Center,
		TextTruncate = o.Wrap and Enum.TextTruncate.None or Enum.TextTruncate.AtEnd, TextWrapped = o.Wrap or false,
		Position = o.Pos or UDim2.new(), Size = o.Dim or UDim2.new(1, 0, 0, 18), AnchorPoint = o.Anchor or Vector2.zero,
		AutomaticSize = o.Auto or Enum.AutomaticSize.None, ZIndex = o.Z or 1, LayoutOrder = o.Order or 0,
	}, parent)
end
function __TH.ico(parent, name, size, pos, color, anchor)
	return __TH.new("ImageLabel", { BackgroundTransparency = 1, Image = __TH.Icons[name] or "", ImageColor3 = color or __TH.C.text,
		Size = UDim2.fromOffset(size, size), Position = pos or UDim2.new(), AnchorPoint = anchor or Vector2.zero }, parent)
end
__TH.CENTER = UDim2.fromScale(0.5, 0.5)
function __TH.btn(parent, o)
	local base, hov = o.Color or __TH.C.row, o.Hover or __TH.C.rowHover
	local b = __TH.new("TextButton", {
		AutoButtonColor = false, Text = o.Text or "", Font = Enum.Font.GothamMedium, TextSize = o.TextSize or 13,
		TextColor3 = o.TextColor or __TH.C.text, BackgroundColor3 = base, BackgroundTransparency = o.Transparency or 0,
		Size = o.Size or UDim2.fromOffset(100, 32), Position = o.Position or UDim2.new(), AnchorPoint = o.Anchor or Vector2.zero,
		LayoutOrder = o.Order or 0, ZIndex = o.Z or 1,
	}, parent)
	__TH.corner(b, o.Radius or 8)
	if o.Stroke then __TH.stroke(b, o.Stroke, 1, 0.55) end
	local motion = __TH.new("UIScale", { Scale = 1 }, b)
	b.MouseEnter:Connect(function()
		__TH.tw(b, 0.14, { BackgroundColor3 = hov })
		if not __TH.UIS.TouchEnabled then __TH.tw(motion, 0.14, { Scale = 1.025 }, Enum.EasingStyle.Quint) end
	end)
	b.MouseLeave:Connect(function()
		__TH.tw(b, 0.14, { BackgroundColor3 = base })
		__TH.tw(motion, 0.14, { Scale = 1 }, Enum.EasingStyle.Quint)
	end)
	if o.Callback then
		b.Activated:Connect(function()
			__TH.tw(motion, 0.07, { Scale = 0.965 }, Enum.EasingStyle.Quad)
			task.delay(0.075, function() if motion.Parent then __TH.tw(motion, 0.16, { Scale = 1 }, Enum.EasingStyle.Back) end end)
			local ok, e = pcall(o.Callback, b); if not ok then __TH.warnf(e) end
		end)
	end
	return b
end
function __TH.iconBtn(parent, iconName, size, pos, cb, o)
	o = o or {}
	local b = __TH.btn(parent, { Size = UDim2.fromOffset(size, size), Position = pos, Callback = cb, Radius = o.Radius or math.floor(size / 2),
		Color = o.Color or __TH.C.row, Hover = o.Hover, Transparency = o.Transparency, Anchor = o.Anchor, Z = o.Z, Order = o.Order })
	local i = __TH.ico(b, iconName, math.floor(size * (o.Scale or 0.5)), __TH.CENTER, o.IconColor or __TH.C.text, Vector2.new(0.5, 0.5))
	return b, i
end

--========================== 5. LOCAL STORE (JSON cache) ==========================
__TH.ROOT_DIR, __TH.CACHE_DIR = __TH.CONFIG.FOLDER, __TH.CONFIG.FOLDER .. "/cache"
__TH.IMG_DIR, __TH.AUD_DIR = __TH.CACHE_DIR .. "/img", __TH.CACHE_DIR .. "/audio"
__TH.DATA_FILE = __TH.ROOT_DIR .. "/data.json"
__TH.data = { version = 1, playlists = {}, songs = {}, likes = {}, assets = {}, settings = {} }

function __TH.mkdir(p)
	if not __TH.CAP.write then return end
	pcall(function() if not (isfolder and isfolder(p)) then makefolder(p) end end)
end
function __TH.loadData()
	if not __TH.CAP.write then return end
	__TH.mkdir(__TH.ROOT_DIR); __TH.mkdir(__TH.CACHE_DIR); __TH.mkdir(__TH.IMG_DIR); __TH.mkdir(__TH.AUD_DIR)
	if isfile(__TH.DATA_FILE) then
		local ok, dec = pcall(function() return __TH.HttpService:JSONDecode(readfile(__TH.DATA_FILE)) end)
		if ok and type(dec) == "table" and dec.version == 1 then
			for k in pairs(__TH.data) do if type(dec[k]) == "table" then __TH.data[k] = dec[k] end end
		end
	end
end
__TH.saveToken = 0
function __TH.flushData()
	if not __TH.CAP.write then return end
	pcall(function() writefile(__TH.DATA_FILE, __TH.HttpService:JSONEncode(__TH.data)) end)
end
function __TH.saveData()
	if not __TH.CAP.write then return end
	__TH.saveToken = __TH.saveToken + 1
	local t = __TH.saveToken
	task.delay(0.4, function() if t == __TH.saveToken then __TH.flushData() end end)
end

--========================== 6. ASSET RESOLVER (decal id / url / rbxassetid) ==========================
__TH.AUDIO_EXT = { mp3 = true, ogg = true }
__TH.IMAGE_EXT = { png = true, jpg = true, jpeg = true, bmp = true, tga = true }

-- audio: downloaded once into cache/audio (kept)
function __TH.downloadCached(url)
	if not (__TH.CAP.request and __TH.CAP.write and __TH.CAP.asset) then
		return nil, "executor lacks request / writefile / getcustomasset"
	end
	local ext = (url:match("%.(%a%w%w%w?)[%?#]") or url:match("%.(%a%w%w%w?)$") or ""):lower()
	if not __TH.AUDIO_EXT[ext] then ext = "mp3" end
	local path = string.format("%s/%s.%s", __TH.AUD_DIR, __TH.djb2(url), ext)
	if not isfile(path) then
		local ok, res = pcall(__TH.httpRequest, { Url = url, Method = "GET" })
		if not ok or type(res) ~= "table" then return nil, "request failed" end
		local good = res.Success
		if good == nil then good = (res.StatusCode or 0) >= 200 and (res.StatusCode or 0) < 300 end
		if not good or type(res.Body) ~= "string" or #res.Body == 0 then return nil, "download failed (" .. tostring(res.StatusCode) .. ")" end
		if #res.Body > 40 * 1024 * 1024 then return nil, "file too large" end
		if not pcall(writefile, path, res.Body) then return nil, "writefile failed" end
	end
	local ok, asset = pcall(__TH.getAsset, path)
	if ok and asset then return asset end
	return nil, "getcustomasset failed"
end

function __TH.decalToImage(id)
	local key = "d" .. id
	if __TH.data.assets[key] then return __TH.data.assets[key] end
	local out = "rbxassetid://" .. id -- fallback: use id as-is
	local ok, objs = pcall(function() return game:GetObjects("rbxassetid://" .. id) end)
	if ok and type(objs) == "table" then
		for _, o in ipairs(objs) do
			local tex
			if o:IsA("Decal") or o:IsA("Texture") then tex = o.Texture
			else local d = o:FindFirstChildWhichIsA("Decal", true); tex = d and d.Texture end
			if tex and tex ~= "" then
				local n = tex:match("id=(%d+)") or tex:match("rbxassetid://(%d+)")
				if n then out = "rbxassetid://" .. n; break end
			end
		end
		for _, o in ipairs(objs) do pcall(function() o:Destroy() end) end
	end
	__TH.data.assets[key] = out; __TH.saveData()
	return out
end

-- images: local file, deleted after IMG_TTL seconds without use, wiped on every run / destroy
__TH.IMG_TTL = 60
__TH.imgByUrl, __TH.inflight, __TH.imageMemo = {}, {}, {}  -- url -> {path,last} | url -> true | input -> asset

function __TH.sniffImageExt(b)
	if b:sub(1, 8) == "\137PNG\r\n\26\n" then return "png" end
	if b:sub(1, 3) == "\255\216\255" then return "jpg" end
	if b:sub(1, 2) == "BM" then return "bmp" end
end
function __TH.cachedImageAsset(url)
	local rec = __TH.imgByUrl[url]
	if rec and isfile(rec.path) then
		local ok, asset = pcall(__TH.getAsset, rec.path)
		if ok and asset then rec.last = os.clock(); return asset end
	end
end
function __TH.downloadImage(url)
	local ok, res = pcall(__TH.httpRequest, { Url = url, Method = "GET" })
	if not ok or type(res) ~= "table" then return nil, "request failed" end
	local good = res.Success
	if good == nil then good = (res.StatusCode or 0) >= 200 and (res.StatusCode or 0) < 300 end
	local b = res.Body
	if not good or type(b) ~= "string" or #b == 0 then return nil, "download failed (" .. tostring(res.StatusCode) .. ")" end
	if #b > 8 * 1024 * 1024 then return nil, "image too large" end
	local ext = __TH.sniffImageExt(b)
	if not ext then return nil, "not a png/jpg/bmp image" end
	local path = string.format("%s/%s.%s", __TH.IMG_DIR, __TH.djb2(url), ext)
	if not pcall(writefile, path, b) then return nil, "writefile failed" end
	__TH.imgByUrl[url] = { path = path, last = os.clock() }
	local okA, asset = pcall(__TH.getAsset, path)
	if okA and asset then return asset end
	return nil, "getcustomasset failed"
end
function __TH.imageFromUrl(url)
	if not (__TH.CAP.request and __TH.CAP.write and __TH.CAP.asset) then return nil, "executor lacks request / writefile / getcustomasset" end
	local hit = __TH.cachedImageAsset(url)
	if hit then return hit end
	local t0 = os.clock()
	while __TH.inflight[url] and os.clock() - t0 < 15 do task.wait(0.05) end -- one download per url
	hit = __TH.cachedImageAsset(url)
	if hit then return hit end
	__TH.inflight[url] = true
	local ok, a, b = pcall(__TH.downloadImage, url)
	__TH.inflight[url] = nil
	if not ok then return nil, tostring(a) end
	return a, b
end

function __TH.wipeDir(dir)
	if not (__TH.CAP.write and __TH.CAP.delete) then return end
	local ok, files = pcall(listfiles, dir)
	if not ok or type(files) ~= "table" then return end
	for _, f in ipairs(files) do pcall(delfile, f) end
end
function __TH.sweepImages()
	local now = os.clock()
	for url, rec in pairs(__TH.imgByUrl) do
		if now - rec.last > __TH.IMG_TTL and not __TH.inflight[url] then
			__TH.imgByUrl[url] = nil
			__TH.imageMemo[url] = nil
			pcall(delfile, rec.path)
		end
	end
end
-- every run starts with no downloaded media; the song list (data.json) is kept and files are fetched again on demand
function __TH.wipeMedia()
	if not (__TH.CAP.write and __TH.CAP.delete) then return end
	for _, dir in ipairs({ __TH.CACHE_DIR, __TH.IMG_DIR, __TH.AUD_DIR, __TH.Media.DIR }) do
		local ok, files = pcall(listfiles, dir)
		if ok and type(files) == "table" then
			for _, f in ipairs(files) do
				local ext = tostring(f):match("%.(%w+)$")
				ext = ext and ext:lower()
				if ext and (__TH.AUDIO_EXT[ext] or __TH.IMAGE_EXT[ext]) then pcall(delfile, f) end
			end
		end
	end
end
function __TH.initImageCache()
	__TH.wipeDir(__TH.IMG_DIR) -- fresh run: delete every cached image
	if __TH.CAP.write and __TH.CAP.delete then -- legacy images from the old flat cache folder
		local ok, files = pcall(listfiles, __TH.CACHE_DIR)
		if ok and type(files) == "table" then
			for _, f in ipairs(files) do
				local ext = tostring(f):match("%.(%a+)$")
				if ext and __TH.IMAGE_EXT[ext:lower()] then pcall(delfile, f) end
			end
		end
	end
	local alive = true
	__TH.track(function() alive = false; __TH.wipeDir(__TH.IMG_DIR) end) -- destroy: stop sweeper + delete images
	task.spawn(function()
		while alive do
			task.wait(10)
			if alive then pcall(__TH.sweepImages) end
		end
	end)
end

--========================== 6b. YOUTUBE / SPOTIFY MEDIA (one mp3 + one cover per video id) ==========================
__TH.Media = { inflight = {}, coverFlight = {}, DIR = __TH.CACHE_DIR .. "/yt", MAX_BYTES = 40 * 1024 * 1024 }
__TH.Media.UA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
__TH.Media.HOSTS = { ["youtube.com"] = true, ["www.youtube.com"] = true, ["m.youtube.com"] = true, ["music.youtube.com"] = true,
	["youtu.be"] = true, ["youtube-nocookie.com"] = true, ["www.youtube-nocookie.com"] = true }

function __TH.Media.videoId(raw)
	raw = tostring(raw or ""):match("^%s*(.-)%s*$")
	if raw == "" or raw:find("%s") then return nil end
	local host, rest = raw:gsub("^[Hh][Tt][Tt][Pp][Ss]?://", ""):match("^([^/%?#]+)(.*)$")
	if not host then return nil end
	host = host:lower()
	if not __TH.Media.HOSTS[host] then return nil end
	local id
	if host == "youtu.be" then
		id = rest:match("^/([%w_%-]+)")
	else
		id = rest:match("^/watch/?%?v=([%w_%-]+)") or rest:match("^/watch/?%?[^#]-&v=([%w_%-]+)")
			or rest:match("^/shorts/([%w_%-]+)") or rest:match("^/embed/([%w_%-]+)") or rest:match("^/live/([%w_%-]+)")
	end
	if id and #id == 11 then return id end
end
function __TH.Media.spotifyId(raw)
	raw = tostring(raw or ""):match("^%s*(.-)%s*$")
	local id = raw:match("^spotify:track:(%w+)$")
	if not id then
		local path = raw:match("^https?://open%.spotify%.com/(.*)$") or raw:match("^open%.spotify%.com/(.*)$")
		if path then
			path = path:gsub("^intl%-[%a%-]+/", "")
			id = path:match("^track/(%w+)")
		end
	end
	if id and #id == 22 then return id end
end
function __TH.Media.watchUrl(id) return "https://www.youtube.com/watch?v=" .. id end
function __TH.Media.truncate(text, maxBytes)
	if #text <= maxBytes then return text end
	local cut = maxBytes
	-- never split a UTF-8 sequence (Thai is 3 bytes per character)
	while cut > 0 and string.byte(text, cut + 1) >= 128 and string.byte(text, cut + 1) < 192 do cut = cut - 1 end
	return (text:sub(1, cut):match("^(.-)%s*$"))
end
function __TH.Media.sniffAudio(b)
	if type(b) ~= "string" or #b < 4096 then return nil end
	if b:sub(1, 4) == "OggS" then return "ogg" end
	if b:sub(1, 3) == "ID3" then return "mp3" end
	local b1, b2 = string.byte(b, 1, 2)
	if b1 == 255 and (b2 == 251 or b2 == 250 or b2 == 243 or b2 == 242 or b2 == 227 or b2 == 226) then return "mp3" end
end

function __TH.Media.request(url, method, body, headers)
	local h = { ["User-Agent"] = __TH.Media.UA, ["Accept"] = "*/*" }
	for k, v in pairs(headers or {}) do h[k] = v end
	local ok, res = pcall(__TH.httpRequest, { Url = url, Method = method or "GET", Headers = h, Body = body })
	if not ok or type(res) ~= "table" then return nil end
	local good = res.Success
	if good == nil then good = (res.StatusCode or 0) >= 200 and (res.StatusCode or 0) < 300 end
	if good and type(res.Body) == "string" then return res.Body end
end
function __TH.Media.decode(body)
	if not body then return nil end
	local ok, value = pcall(function() return __TH.HttpService:JSONDecode(body) end)
	if ok and type(value) == "table" then return value end
end
function __TH.Media.json(url, referer)
	return __TH.Media.decode(__TH.Media.request(url, "GET", nil, referer and { Referer = referer } or nil))
end

function __TH.Media.title(id)
	local meta = __TH.Media.json("https://www.youtube.com/oembed?format=json&url=" .. __TH.urlEncode(__TH.Media.watchUrl(id)))
	if meta and type(meta.title) == "string" then return meta.title end
end

function __TH.Media.findRenderer(node, depth)
	if type(node) ~= "table" or depth > 40 then return nil end
	local v = node.videoRenderer
	if type(v) == "table" and type(v.videoId) == "string" and #v.videoId == 11 then return v end
	if node[1] ~= nil then -- arrays in order, so the top search hit wins
		for _, child in ipairs(node) do
			local hit = __TH.Media.findRenderer(child, depth + 1)
			if hit then return hit end
		end
	else
		for _, child in pairs(node) do
			local hit = __TH.Media.findRenderer(child, depth + 1)
			if hit then return hit end
		end
	end
end
function __TH.Media.search(query)
	local payload = __TH.HttpService:JSONEncode({ query = query,
		context = { client = { clientName = "WEB", clientVersion = "2.20260101.00.00", hl = "en", gl = "US" } } })
	local data = __TH.Media.decode(__TH.Media.request("https://www.youtube.com/youtubei/v1/search?prettyPrint=false", "POST", payload,
		{ ["Content-Type"] = "application/json", Origin = "https://www.youtube.com", Referer = "https://www.youtube.com/" }))
	local hit = data and __TH.Media.findRenderer(data, 0)
	if hit then return hit.videoId end
end

-- Spotify audio is not downloadable: the track is matched to the top YouTube result
function __TH.Media.fromSpotify(trackId)
	local trackUrl = "https://open.spotify.com/track/" .. trackId
	local meta = __TH.Media.json("https://open.spotify.com/oembed?url=" .. __TH.urlEncode(trackUrl))
	if not meta or type(meta.title) ~= "string" then return nil, "could not read the Spotify track" end
	local page = __TH.Media.request("https://open.spotify.com/embed/track/" .. trackId)
	local artist = page and (page:match('"artists"%s*:%s*%[%s*{[^}]-"name"%s*:%s*"([^"]+)"') or page:match('"subtitle"%s*:%s*"([^"]+)"'))
	local query = (artist and (artist .. " - ") or "") .. meta.title .. " official audio"
	local id = __TH.Media.search(query)
	if not id then return nil, "no YouTube match for this Spotify track" end
	return { videoId = id, title = meta.title, cover = type(meta.thumbnail_url) == "string" and meta.thumbnail_url or nil }
end

function __TH.Media.audioPath(id)
	for _, ext in ipairs({ "mp3", "ogg" }) do
		local path = __TH.Media.DIR .. "/" .. id .. "." .. ext
		if isfile(path) then return path end
	end
end

function __TH.Media.convert(id, progress)
	local watch = __TH.urlEncode(__TH.Media.watchUrl(id))
	local key = __TH.CONFIG.YT_CONVERTER_KEY ~= "" and ("&apikey=" .. __TH.urlEncode(__TH.CONFIG.YT_CONVERTER_KEY)) or ""
	local function grab(url, referer)
		if type(url) ~= "string" or not url:match("^https?://") then return nil end
		local body = __TH.Media.request(url, "GET", nil, { Referer = referer })
		if body and #body <= __TH.Media.MAX_BYTES then
			local ext = __TH.Media.sniffAudio(body)
			if ext then return body, ext end
		end
	end
	local servers = {
		{ name = "savenow.to", init = "https://p.savenow.to/ajax/download.php?format=mp3&audio_quality=128&url=", prog = "https://p.savenow.to/ajax/progress.php?id=", ref = "https://p.savenow.to/" },
		{ name = "oceansaver.in", init = "https://p.oceansaver.in/ajax/download.php?copyright=0&format=mp3&url=", prog = "https://p.oceansaver.in/ajax/progress.php?id=", ref = "https://loader.to/" },
		{ name = "loader.to", init = "https://loader.to/ajax/download.php?button=1&start=1&end=1&format=mp3&url=", prog = "https://loader.to/ajax/progress.php?id=", ref = "https://loader.to/" },
	}
	for i, sv in ipairs(servers) do
		progress(string.format("Converting on %s (%d/%d)...", sv.name, i, #servers + 1))
		local job = __TH.Media.json(sv.init .. watch .. key, sv.ref)
		if job and job.id then
			local poll = sv.prog .. __TH.urlEncode(tostring(job.id))
			if type(job.progress_url) == "string" and job.progress_url:match("^https://") then poll = job.progress_url end
			for _ = 1, 45 do
				task.wait(1.4)
				local st = __TH.Media.json(poll, sv.ref)
				if st then
					if type(st.download_url) == "string" and #st.download_url > 10 then
						progress("Saving mp3...")
						local body, ext = grab(st.download_url, sv.ref)
						if body then return body, ext end
						break
					elseif tonumber(st.success) == 0 and tostring(st.text or ""):lower():find("error") then
						break
					end
				end
			end
		end
	end
	progress("Trying fallback server...")
	local ref = "https://api.vevioz.com/"
	local job = __TH.Media.decode(__TH.Media.request("https://api.vevioz.com/api/v1/jobs", "POST",
		__TH.HttpService:JSONEncode({ url = __TH.Media.watchUrl(id), format = "mp3", quality = "128" }), { ["Content-Type"] = "application/json" }))
	if job then
		local direct = job.download_url or job.url
		if direct then return grab(direct, ref) end
		if job.job_id then
			local tok = job.token and ("?token=" .. __TH.urlEncode(tostring(job.token))) or ""
			for _ = 1, 20 do
				task.wait(1.5)
				local st = __TH.Media.json("https://api.vevioz.com/api/v1/jobs/" .. __TH.urlEncode(tostring(job.job_id)) .. tok)
				if st and (st.download_url or st.url) then return grab(st.download_url or st.url, ref) end
			end
		end
	end
end

-- yields; every caller asking for the same video id shares one download and one file
function __TH.Media.ensureAudio(id, progress)
	if not (__TH.CAP.request and __TH.CAP.write and __TH.CAP.asset) then return nil, "executor lacks request / writefile / getcustomasset" end
	while __TH.Media.inflight[id] do task.wait(0.1) end
	local path = __TH.Media.audioPath(id)
	if path then return path end
	__TH.Media.inflight[id] = true
	local ok, result, err = pcall(function()
		__TH.mkdir(__TH.Media.DIR)
		local body, ext = __TH.Media.convert(id, progress or function() end)
		if not body then return nil, "every converter server failed for this video" end
		local target = __TH.Media.DIR .. "/" .. id .. "." .. ext
		if not pcall(writefile, target, body) then return nil, "writefile failed" end
		return target
	end)
	__TH.Media.inflight[id] = nil
	if not ok then return nil, tostring(result) end
	return result, err
end

-- cover strings stay https so other users can load them from the shared database
function __TH.Media.coverString(id, spotifyThumb)
	if spotifyThumb and __TH.Media.isSpotifyImage(spotifyThumb) then return (spotifyThumb:gsub("#.*$", "")) .. "#yt=" .. id end
	return "https://i.ytimg.com/vi/" .. id .. "/hqdefault.jpg"
end
function __TH.Media.isSpotifyImage(url)
	local host = tostring(url):match("^https://([^/%?#]+)/")
	return host ~= nil and (host == "i.scdn.co" or host:match("^image%-cdn[%w%-]*%.spotifycdn%.com$") ~= nil)
end
function __TH.Media.coverId(url)
	local id = url:match("^https://i%.ytimg%.com/vi/([%w_%-]+)/[%w]+%.jpg$")
	if not id and __TH.Media.isSpotifyImage(url) then id = url:match("#yt=([%w_%-]+)$") end
	if id and #id == 11 then return id end
end
function __TH.Media.coverAsset(id, url)
	if not (__TH.CAP.request and __TH.CAP.write and __TH.CAP.asset) then return nil end
	while __TH.Media.coverFlight[id] do task.wait(0.05) end
	local path
	for _, ext in ipairs({ "jpg", "png" }) do
		local p = __TH.Media.DIR .. "/" .. id .. "." .. ext
		if isfile(p) then path = p break end
	end
	if not path then
		__TH.Media.coverFlight[id] = true
		pcall(function()
			__TH.mkdir(__TH.Media.DIR)
			for _, candidate in ipairs({ (url:gsub("#.*$", "")), "https://i.ytimg.com/vi/" .. id .. "/mqdefault.jpg" }) do
				local body = __TH.Media.request(candidate)
				local ext = body and #body <= 8 * 1024 * 1024 and __TH.sniffImageExt(body)
				if ext == "jpg" or ext == "png" then
					local target = __TH.Media.DIR .. "/" .. id .. "." .. ext
					writefile(target, body)
					path = target
					return
				end
			end
		end)
		__TH.Media.coverFlight[id] = nil
	end
	if path then
		local ok, asset = pcall(__TH.getAsset, path)
		if ok and asset then return asset end
	end
end

-- delete the shared files once no saved song points at the video any more
function __TH.Media.release(source)
	local id = __TH.Media.videoId(source)
	if not (id and delfile) or __TH.Media.inflight[id] then return end
	for _, s in ipairs(__TH.data.songs) do
		if __TH.Media.videoId(s.source) == id then return end
	end
	for _, ext in ipairs({ "mp3", "ogg", "jpg", "png" }) do
		local path = __TH.Media.DIR .. "/" .. id .. "." .. ext
		if isfile(path) then pcall(delfile, path) end
	end
end

function __TH.resolveImage(input)
	if input == nil or input == "" then return nil end
	input = tostring(input)
	local videoId = __TH.Media.coverId(input)
	if videoId then return __TH.Media.coverAsset(videoId, input) end -- persistent, not swept
	if __TH.imageMemo[input] then
		local rec = __TH.imgByUrl[input]
		if rec then rec.last = os.clock() end -- memo hit counts as "used"
		return __TH.imageMemo[input]
	end
	local out
	if input:match("^rbxasset://") then out = input
	else
		local id = input:match("^rbxassetid://(%d+)$") or input:match("^(%d+)$")
			or input:match("roblox%.com/.-[?&]id=(%d+)") or input:match("create%.roblox%.com/store/asset/(%d+)")
		if id then out = __TH.decalToImage(id)
		elseif __TH.validHttps(input) then out = (__TH.imageFromUrl(input)) end
	end
	if out then __TH.imageMemo[input] = out end -- failures are NOT memoized, so they retry
	return out
end
function __TH.setImage(img, input)
	img:SetAttribute("src", tostring(input or ""))
	img.Image = ""
	if not input or input == "" then return end
	task.spawn(function()
		local r = __TH.resolveImage(input)
		if r and img.Parent and img:GetAttribute("src") == tostring(input) then img.Image = r end
	end)
end
function __TH.resolveAudio(song)
	if song.source_type == "id" then
		local id = tostring(song.source):match("(%d+)")
		if not id then return nil, "bad music id" end
		return "rbxassetid://" .. id
	end
	local videoId = __TH.Media.videoId(song.source)
	if videoId then
		local path, err = __TH.Media.ensureAudio(videoId)
		if not path then return nil, err end
		local ok, asset = pcall(__TH.getAsset, path)
		if ok and asset then return asset end
		return nil, "getcustomasset failed"
	end
	return __TH.downloadCached(tostring(song.source))
end

--========================== 7. SUPABASE REST CLIENT ==========================
function __TH.SBEnabled()
	return __TH.CAP.request and __TH.CONFIG.SUPABASE_URL:match("^https://") ~= nil and __TH.CONFIG.SUPABASE_ANON_KEY ~= ""
end
function __TH.supabaseBase()
	local u = __TH.CONFIG.SUPABASE_URL:gsub("/+$", "")
	u = u:gsub("/rest/v1$", "")
	return u
end
function __TH.SBCall(method, path, body, prefer)
	if not __TH.SBEnabled() then return false, "Supabase not configured" end
	local headers = {
		["apikey"] = __TH.CONFIG.SUPABASE_ANON_KEY, ["Content-Type"] = "application/json",
		["Prefer"] = prefer or "return=representation", ["x-user-id"] = __TH.USER_ID, -- read by the RLS helper in the SQL file
	}
	if not __TH.CONFIG.SUPABASE_ANON_KEY:match("^sb_") then -- legacy JWT keys also go in Authorization
		headers["Authorization"] = "Bearer " .. __TH.CONFIG.SUPABASE_ANON_KEY
	end
	local ok, res = pcall(__TH.httpRequest, {
		Url = __TH.supabaseBase() .. "/rest/v1/" .. path, Method = method, Headers = headers,
		Body = body ~= nil and __TH.HttpService:JSONEncode(body) or nil,
	})
	if not ok or type(res) ~= "table" then return false, tostring(res) end
	local good = res.Success
	if good == nil then good = (res.StatusCode or 0) >= 200 and (res.StatusCode or 0) < 300 end
	if not good then return false, tostring(res.StatusCode) .. " " .. tostring(res.Body):sub(1, 160) end
	if type(res.Body) ~= "string" or res.Body == "" then return true, nil end
	local dok, dec = pcall(function() return __TH.HttpService:JSONDecode(res.Body) end)
	return true, dok and dec or nil
end

function __TH.remotePlaylist(p)
	return { id = p.id, owner_id = p.owner_id, creator_name = p.creator_name, name = p.name, cover = p.cover or "", is_public = p.is_public }
end
function __TH.remoteSong(s)
	return { id = s.id, playlist_id = s.playlist_id, owner_id = s.owner_id, creator_name = s.creator_name, title = s.title,
		source_type = s.source_type, source = s.source, cover = s.cover or "", is_public = s.is_public, position = s.position or 0 }
end
function __TH.cleanTerm(t) return __TH.urlEncode((tostring(t):gsub("[%*%(%),\"\\%%_]", ""):sub(1, 40))) end

__TH.Global = {}
__TH.ME = __TH.urlEncode(__TH.USER_ID)
function __TH.Global.publicPlaylists() return __TH.SBCall("GET", "playlists?is_public=eq.true&order=created_at.desc&limit=40") end
function __TH.Global.search(term)
	local t = __TH.cleanTerm(term)
	if t == "" then return __TH.Global.publicPlaylists() end
	return __TH.SBCall("GET", string.format("playlists?is_public=eq.true&or=(name.ilike.*%s*,creator_name.ilike.*%s*)&order=created_at.desc&limit=40", t, t))
end
function __TH.Global.songs(playlistId)
	if not __TH.isUuid(playlistId) then return false, "bad id" end
	return __TH.SBCall("GET", "songs?playlist_id=eq." .. playlistId .. "&is_public=eq.true&order=position.asc,created_at.asc")
end
function __TH.Global.autoplayPool() return __TH.SBCall("GET", "songs?is_public=eq.true&order=created_at.desc&limit=50") end
function __TH.Global.pushPlaylist(pl, songs)
	if type(songs) ~= "table" or #songs == 0 then
		return false, "Cannot publish an empty playlist. Add at least one song first."
	end
	-- Store the parent as private first. The database only allows Public after public songs exist.
	local parent = __TH.remotePlaylist(pl)
	parent.is_public = false
	local ok, err = __TH.SBCall("POST", "playlists?on_conflict=id", { parent }, "resolution=merge-duplicates,return=minimal")
	if not ok then return false, err end
	local rows = {}
	for i, song in ipairs(songs) do
		local row = __TH.remoteSong(song)
		row.is_public = true
		rows[i] = row
	end
	ok, err = __TH.SBCall("POST", "songs?on_conflict=id", rows, "resolution=merge-duplicates,return=minimal")
	if not ok then return false, err end
	local publishOk, publishErr = __TH.SBCall("PATCH", string.format("playlists?id=eq.%s&owner_id=eq.%s", pl.id, __TH.ME), { is_public = true }, "return=minimal")
	if not publishOk then
		__TH.SBCall("PATCH", string.format("songs?playlist_id=eq.%s&owner_id=eq.%s", pl.id, __TH.ME), { is_public = false }, "return=minimal")
		return false, publishErr
	end
	return true
end
function __TH.Global.pushSong(s)
	return __TH.SBCall("POST", "songs?on_conflict=id", { __TH.remoteSong(s) }, "resolution=merge-duplicates,return=minimal")
end
function __TH.Global.unpublish(plId)
	if not __TH.isUuid(plId) then return false, "bad id" end
	local ok, err = __TH.SBCall("PATCH", string.format("playlists?id=eq.%s&owner_id=eq.%s", plId, __TH.ME), { is_public = false }, "return=minimal")
	if not ok then return false, err end
	return __TH.SBCall("PATCH", string.format("songs?playlist_id=eq.%s&owner_id=eq.%s", plId, __TH.ME), { is_public = false }, "return=minimal")
end
function __TH.Global.deleteSong(id)
	if not __TH.isUuid(id) then return false end
	return __TH.SBCall("DELETE", string.format("songs?id=eq.%s&owner_id=eq.%s", id, __TH.ME), nil, "return=minimal")
end
function __TH.Global.deletePlaylist(id)
	if not __TH.isUuid(id) then return false end
	return __TH.SBCall("DELETE", string.format("playlists?id=eq.%s&owner_id=eq.%s", id, __TH.ME), nil, "return=minimal")
end
function __TH.Global.likes() return __TH.SBCall("GET", string.format("playlist_likes?user_id=eq.%s&select=playlist_id,playlists(*)&order=created_at.desc", __TH.ME)) end
function __TH.Global.like(plId)
	return __TH.SBCall("POST", "playlist_likes?on_conflict=user_id,playlist_id", { user_id = __TH.USER_ID, playlist_id = plId }, "resolution=ignore-duplicates,return=minimal")
end
function __TH.Global.unlike(plId)
	if not __TH.isUuid(plId) then return false end
	return __TH.SBCall("DELETE", string.format("playlist_likes?user_id=eq.%s&playlist_id=eq.%s", __TH.ME, plId), nil, "return=minimal")
end

--========================== 8. LIBRARY (my playlists / songs / likes) ==========================
__TH.Lib = {}
function __TH.Lib.allSong()
	for _, p in ipairs(__TH.data.playlists) do if p.system and p.owner_id == __TH.USER_ID then return p end end
	local p = { id = __TH.guid(), owner_id = __TH.USER_ID, creator_name = __TH.CREATOR, name = "All song", cover = "", is_public = false, system = true }
	table.insert(__TH.data.playlists, p); __TH.saveData()
	return p
end
function __TH.Lib.myPlaylists()
	__TH.Lib.allSong()
	local out = {}
	for _, p in ipairs(__TH.data.playlists) do if p.owner_id == __TH.USER_ID then out[#out + 1] = p end end
	table.sort(out, function(a, b)
		if (a.system or false) ~= (b.system or false) then return a.system == true end
		return (a.ts or 0) < (b.ts or 0)
	end)
	return out
end
function __TH.Lib.findPlaylist(id) for _, p in ipairs(__TH.data.playlists) do if p.id == id then return p end end end
function __TH.Lib.songsOf(plId)
	local out = {}
	for _, s in ipairs(__TH.data.songs) do if s.playlist_id == plId and s.owner_id == __TH.USER_ID then out[#out + 1] = s end end
	table.sort(out, function(a, b) if (a.position or 0) ~= (b.position or 0) then return (a.position or 0) < (b.position or 0) end return (a.ts or 0) < (b.ts or 0) end)
	return out
end
function __TH.Lib.allMySongs()
	local out = {}
	for _, s in ipairs(__TH.data.songs) do if s.owner_id == __TH.USER_ID then out[#out + 1] = s end end
	return out
end
function __TH.Lib.createPlaylist(args)
	local name = tostring(args.name or ""):gsub("^%s+", ""):gsub("%s+$", "")
	if name == "" or #name > 80 then return nil, "name must be 1-80 chars" end
	local cover, cerr = __TH.normalizeCover(args.cover)
	if not cover then return nil, cerr end
	local p = { id = __TH.guid(), owner_id = __TH.USER_ID, creator_name = __TH.CREATOR, name = name, cover = cover, is_public = false, ts = os.time() }
	table.insert(__TH.data.playlists, p); __TH.saveData()
	return p
end
-- RULE: only my own songs may live in my own playlists
function __TH.Lib.addExisting(song, plId)
	local pl = __TH.Lib.findPlaylist(plId)
	if not pl or pl.owner_id ~= __TH.USER_ID then return false, "unknown playlist" end
	if type(song) ~= "table" or song.owner_id ~= __TH.USER_ID then return false, "cannot add another creator's song to your playlist" end
	song.playlist_id = plId; song.is_public = pl.is_public
	song.position = #__TH.Lib.songsOf(plId) + 1
	__TH.saveData()
	return true
end
function __TH.Lib.titleKey(title)
	return (tostring(title or ""):gsub("%s+", " "):match("^ ?(.-) ?$"):lower())
end
function __TH.Lib.titleTaken(title)
	local key = __TH.Lib.titleKey(title)
	for _, s in ipairs(__TH.data.songs) do
		if s.owner_id == __TH.USER_ID and __TH.Lib.titleKey(s.title) == key then return true end
	end
	return false
end
function __TH.Lib.coverForVideo(videoId)
	for _, s in ipairs(__TH.data.songs) do
		if s.cover and s.cover ~= "" and __TH.Media.videoId(s.source) == videoId and __TH.Media.coverId(s.cover) == videoId then return s.cover end
	end
end
-- yields for YouTube / Spotify links (downloads before saving); call inside a thread
function __TH.Lib.addSong(args)
	local pl = args.playlistId and __TH.Lib.findPlaylist(args.playlistId) or __TH.Lib.allSong()
	if not pl or pl.owner_id ~= __TH.USER_ID then return nil, "unknown playlist" end
	local progress = args.progress or function() end
	local title = tostring(args.title or ""):gsub("^%s+", ""):gsub("%s+$", "")
	if #title > 120 then return nil, "title must be 1-120 chars" end
	if title ~= "" and __TH.Lib.titleTaken(title) then return nil, "a song named \"" .. title .. "\" already exists" end
	local cover, cerr = __TH.normalizeCover(args.cover)
	if not cover then return nil, cerr end
	local st, src = args.sourceType, tostring(args.source or "")
	local videoId = st ~= "id" and __TH.Media.videoId(src) or nil
	local spotifyId = st ~= "id" and __TH.Media.spotifyId(src) or nil

	if videoId or spotifyId then
		if not (__TH.CAP.request and __TH.CAP.write and __TH.CAP.asset) then return nil, "executor lacks request/writefile/getcustomasset" end
		local spotify
		if spotifyId then
			progress("Matching Spotify track on YouTube...")
			local err
			spotify, err = __TH.Media.fromSpotify(spotifyId)
			if not spotify then return nil, err end
			videoId = spotify.videoId
		end
		if title == "" then
			local auto = spotify and spotify.title or __TH.Media.title(videoId)
			if not auto then return nil, "could not read the video title - type a song title" end
			title = __TH.Media.truncate(auto, 120)
			if __TH.Lib.titleTaken(title) then return nil, "a song named \"" .. title .. "\" already exists - type another title" end
		end
		st, src = "url", __TH.Media.watchUrl(videoId)
		local path, err = __TH.Media.ensureAudio(videoId, progress)
		if not path then return nil, err end
		if cover == "" then
			cover = __TH.Lib.coverForVideo(videoId) or __TH.Media.coverString(videoId, spotify and spotify.cover)
			__TH.Media.coverAsset(videoId, cover) -- fetch now so the image sits next to the audio
		end
	elseif st == "id" then
		src = src:match("^rbxassetid://(%d+)$") or src:match("^(%d+)$")
		if not src then return nil, "music id must be numeric" end
	elseif st == "url" then
		if not __TH.validHttps(src) then return nil, "paste an https link or a Roblox Music ID" end
		local host = src:match("^https://([^/%?#]+)"):lower()
		if __TH.Media.HOSTS[host] or host == "open.spotify.com" then return nil, "only single YouTube videos and Spotify tracks are supported" end
		if not (__TH.CAP.request and __TH.CAP.write and __TH.CAP.asset) then return nil, "executor lacks request/writefile/getcustomasset" end
	else return nil, "bad source type" end
	if title == "" then return nil, "title must be 1-120 chars" end

	-- the download yielded: re-check everything that could have changed meanwhile
	local failure
	if args.isCancelled and args.isCancelled() then failure = "cancelled"
	elseif __TH.Lib.findPlaylist(pl.id) ~= pl and not pl.system then failure = "playlist was deleted"
	elseif __TH.Lib.titleTaken(title) then failure = "a song named \"" .. title .. "\" already exists" end
	if failure then
		__TH.Media.release(src)
		return nil, failure
	end

	local s = { id = __TH.guid(), playlist_id = pl.id, owner_id = __TH.USER_ID, creator_name = __TH.CREATOR, title = title, source_type = st, source = src,
		cover = cover, is_public = pl.is_public, position = #__TH.Lib.songsOf(pl.id) + 1, ts = os.time() }
	table.insert(__TH.data.songs, s); __TH.saveData()
	if pl.is_public then task.spawn(function() local ok, e = __TH.Global.pushSong(s); if not ok then pl.dirty = true; __TH.saveData(); __TH.warnf("song sync:", e) end end) end
	return s
end
function __TH.Lib.setPublic(pl, value)
	if not pl or pl.owner_id ~= __TH.USER_ID then return false, "You can only change your own playlist." end
	local songs = __TH.Lib.songsOf(pl.id)
	if value and #songs == 0 then
		return false, "This playlist is empty. Add at least one song before making it public."
	end
	pl.is_public = value
	for _, s in ipairs(songs) do s.is_public = value end
	__TH.saveData()
	if not __TH.SBEnabled() then pl.dirty = true; __TH.saveData(); return false, "Supabase not configured - saved locally" end
	local ok, err
	if value then ok, err = __TH.Global.pushPlaylist(pl, songs) else ok, err = __TH.Global.unpublish(pl.id) end
	pl.dirty = not ok; __TH.saveData()
	return ok, err
end
function __TH.Lib.syncDirty()
	if not __TH.SBEnabled() then return end
	for _, p in ipairs(__TH.Lib.myPlaylists()) do
		if p.dirty then
			local ok
			if p.is_public then ok = __TH.Global.pushPlaylist(p, __TH.Lib.songsOf(p.id)) else ok = __TH.Global.unpublish(p.id) end
			if ok then p.dirty = false end
		end
	end
	__TH.saveData()
end
function __TH.Lib.deleteSong(id)
	for i, s in ipairs(__TH.data.songs) do
		if s.id == id and s.owner_id == __TH.USER_ID then
			table.remove(__TH.data.songs, i)
			__TH.Media.release(s.source)
			local pl = __TH.Lib.findPlaylist(s.playlist_id)
			local becameEmpty = pl ~= nil and pl.is_public and #__TH.Lib.songsOf(s.playlist_id) == 0
			if becameEmpty then
				-- Keep the owner's playlist locally, but immediately remove it from the public library.
				pl.is_public = false
				pl.dirty = true
				for _, remaining in ipairs(__TH.data.songs) do
					if remaining.playlist_id == pl.id then remaining.is_public = false end
				end
			end
			__TH.saveData()
			if (s.is_public or becameEmpty) and __TH.SBEnabled() then
				task.spawn(function()
					local songOk, songErr = __TH.Global.deleteSong(id)
					if not songOk then __TH.warnf("song delete sync:", songErr) end
					if becameEmpty then
						local publicOk, publicErr = __TH.Global.unpublish(pl.id)
						if publicOk then pl.dirty = false else __TH.warnf("empty playlist unpublish:", publicErr) end
						__TH.saveData()
					end
				end)
			elseif becameEmpty then
				-- Keep the local state private even while offline; syncDirty retries the unpublish later.
				pl.dirty = true
			end
			return true
		end
	end
	return false
end
function __TH.Lib.deletePlaylist(id)
	local pl = __TH.Lib.findPlaylist(id)
	if not pl or pl.system or pl.owner_id ~= __TH.USER_ID then return false end
	local removed = {}
	for i = #__TH.data.songs, 1, -1 do
		if __TH.data.songs[i].playlist_id == id then removed[#removed + 1] = table.remove(__TH.data.songs, i).source end
	end
	for _, source in ipairs(removed) do __TH.Media.release(source) end
	for i, p in ipairs(__TH.data.playlists) do if p.id == id then table.remove(__TH.data.playlists, i) break end end
	__TH.saveData()
	if __TH.SBEnabled() then task.spawn(__TH.Global.deletePlaylist, id) end
	return true
end
function __TH.Lib.cleanupEmptyPublic()
	local cleaned = 0
	for _, pl in ipairs(__TH.Lib.myPlaylists()) do
		if pl.is_public and #__TH.Lib.songsOf(pl.id) == 0 then
			pl.is_public = false
			pl.dirty = true
			cleaned = cleaned + 1
		end
	end
	if cleaned > 0 then __TH.saveData() end
	return cleaned
end
function __TH.Lib.isLiked(id) return __TH.data.likes[id] ~= nil end
function __TH.Lib.toggleLike(pl) -- yields on network; call inside task.spawn
	if pl.owner_id == __TH.USER_ID then return false end
	if __TH.data.likes[pl.id] then
		__TH.data.likes[pl.id] = nil; __TH.saveData()
		if __TH.SBEnabled() then __TH.Global.unlike(pl.id) end
	else
		__TH.data.likes[pl.id] = __TH.remotePlaylist(pl); __TH.saveData()
		if __TH.SBEnabled() then local ok, e = __TH.Global.like(pl.id); if not ok then __TH.warnf("like sync:", e) end end
	end
	return true
end
function __TH.Lib.likedList()
	local out = {}
	for _, p in pairs(__TH.data.likes) do out[#out + 1] = p end
	table.sort(out, function(a, b) return tostring(a.name) < tostring(b.name) end)
	return out
end

--========================== 9. GUI BASE ==========================
__TH.gui = __TH.new("ScreenGui", { Name = __TH.HttpService:GenerateGUID(false), ResetOnSpawn = false, IgnoreGuiInset = true,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = 999 })
__TH.parentOk = pcall(function()
	if gethui then __TH.gui.Parent = gethui() else __TH.gui.Parent = game:GetService("CoreGui") end
end)
if not __TH.parentOk or not __TH.gui.Parent then __TH.gui.Parent = __TH.LP:WaitForChild("PlayerGui") end
__TH.track(__TH.gui)
__TH.root = __TH.new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 }, __TH.gui)

function __TH.toTopLeft(f)
	if f.AnchorPoint ~= Vector2.zero then
		local p = f.AbsolutePosition - __TH.root.AbsolutePosition
		f.AnchorPoint = Vector2.zero
		f.Position = UDim2.fromOffset(p.X, p.Y)
	end
end
function __TH.isPointer(i) return i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch end
function __TH.isMove(i, active)
	return i == active or (i.UserInputType == Enum.UserInputType.MouseMovement and active.UserInputType == Enum.UserInputType.MouseButton1)
end
function __TH.makeDraggable(handle, target, canStart)
	local active, startPos, origin
	handle.InputBegan:Connect(function(i)
		if __TH.isPointer(i) and (not canStart or canStart(i)) then
			local absolute = target.AbsolutePosition - __TH.root.AbsolutePosition
			active, startPos, origin = i, i.Position, absolute
			target.AnchorPoint = Vector2.zero
			target.Position = UDim2.fromOffset(absolute.X, absolute.Y)
		end
	end)
	__TH.track(__TH.UIS.InputChanged:Connect(function(i)
		if active and __TH.isMove(i, active) then
			local d, rs, sz = i.Position - startPos, __TH.root.AbsoluteSize, target.AbsoluteSize
			target.Position = UDim2.fromOffset(math.clamp(origin.X + d.X, 0, math.max(0, rs.X - sz.X)),
				math.clamp(origin.Y + d.Y, 0, math.max(0, rs.Y - sz.Y)))
		end
	end))
	__TH.track(__TH.UIS.InputEnded:Connect(function(i)
		if active and (i == active or (active.UserInputType == Enum.UserInputType.MouseButton1 and i.UserInputType == Enum.UserInputType.MouseButton1)) then
			active = nil
		end
	end))
end
function __TH.makeResizable(handle, target, minV, maxV)
	local active, startPos, startSize
	handle.InputBegan:Connect(function(i)
		if __TH.isPointer(i) then
			__TH.toTopLeft(target)
			active, startPos, startSize = i, i.Position, target.AbsoluteSize
		end
	end)
	__TH.track(__TH.UIS.InputChanged:Connect(function(i)
		if active and __TH.isMove(i, active) then
			local d = i.Position - startPos
			local room = __TH.root.AbsoluteSize - (target.AbsolutePosition - __TH.root.AbsolutePosition)
			local maxW = math.max(minV.X, math.min(maxV.X, room.X))
			local maxH = math.max(minV.Y, math.min(maxV.Y, room.Y))
			local w = math.clamp(startSize.X + d.X, minV.X, maxW)
			local h = math.clamp(startSize.Y + d.Y, minV.Y, maxH)
			target.Size = UDim2.fromOffset(w, h)
		end
	end))
	__TH.track(__TH.UIS.InputEnded:Connect(function(i)
		if active and (i == active or (active.UserInputType == Enum.UserInputType.MouseButton1 and i.UserInputType == Enum.UserInputType.MouseButton1)) then
			active = nil
		end
	end))
end
function __TH.cornerAccents(f)
	for _, c in ipairs({ { 0, 0, 1, 1 }, { 1, 0, -1, 1 }, { 0, 1, 1, -1 }, { 1, 1, -1, -1 } }) do
		local ax, ay, dx, dy = c[1], c[2], c[3], c[4]
		for _, sz in ipairs({ Vector2.new(16, 2), Vector2.new(2, 16) }) do
			__TH.new("Frame", { BackgroundColor3 = __TH.C.gold, BorderSizePixel = 0, AnchorPoint = Vector2.new(ax, ay),
				Position = UDim2.new(ax, dx * 3, ay, dy * 3), Size = UDim2.fromOffset(sz.X, sz.Y), ZIndex = 30 }, f)
		end
	end
end
function __TH.coverBox(parent, size, pos, anchor)
	local f = __TH.new("Frame", { BackgroundColor3 = __TH.C.crimsonDim, Size = UDim2.fromOffset(size, size), Position = pos or UDim2.new(),
		AnchorPoint = anchor or Vector2.zero, ClipsDescendants = true }, parent)
	__TH.corner(f, 6)
	__TH.ico(f, "music", math.floor(size * 0.45), __TH.CENTER, __TH.C.gold, Vector2.new(0.5, 0.5)).ImageTransparency = 0.4
	local img = __TH.new("ImageLabel", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ScaleType = Enum.ScaleType.Crop, ZIndex = 2 }, f)
	return f, img
end

-- toasts
__TH.toasts = __TH.new("Frame", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -12, 0, 12), Size = UDim2.fromOffset(260, 0),
	AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, ZIndex = 60 }, __TH.root)
__TH.listLayout(__TH.toasts, 6, nil, Enum.HorizontalAlignment.Right)
function __TH.notify(title, body, dur)
	local f = __TH.new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundColor3 = __TH.C.panel, ZIndex = 60 }, __TH.toasts)
	__TH.corner(f, 8); __TH.stroke(f, __TH.C.crimson, 1, 0.3); __TH.pad(f, 10, 8); __TH.listLayout(f, 2)
	__TH.label(f, { Text = tostring(title), Size = 13, Bold = true, Color = __TH.C.gold, Dim = UDim2.new(1, 0, 0, 16), Z = 61 })
	if body and body ~= "" then __TH.label(f, { Text = tostring(body), Size = 12, Color = __TH.C.text, Wrap = true, Dim = UDim2.new(1, 0, 0, 0), Auto = Enum.AutomaticSize.Y, Z = 61, Order = 2 }) end
	task.delay(dur or 3.5, function() if f.Parent then f:Destroy() end end)
end

--========================== 10. PLAYER ENGINE ==========================
__TH.sound = __TH.track(__TH.new("Sound", { Name = "ToxicHubSound", Volume = 1, Looped = false }, __TH.SoundService))
__TH.Player = { queue = {}, order = {}, pos = 0, current = nil, ctx = nil, shuffle = false, repeatOne = false, repeatPlaylist = false,
	history = {}, external = {}, externalAt = -1e9, token = 0, failures = 0, state = "stopped", listeners = {} }
function __TH.emit() for _, f in ipairs(__TH.Player.listeners) do pcall(f) end end

function __TH.Player.refreshExternal()
	if not __TH.SBEnabled() or os.clock() - __TH.Player.externalAt < 300 then return end
	__TH.Player.externalAt = os.clock()
	task.spawn(function()
		local ok, rows = __TH.Global.autoplayPool()
		if ok and type(rows) == "table" then __TH.Player.external = rows end
	end)
end
function __TH.Player.rebuildOrder(cur)
	local n = #__TH.Player.queue
	local order = {}
	for i = 1, n do order[i] = i end
	if __TH.Player.shuffle and n > 1 then
		for i = n, 2, -1 do local j = math.random(i); order[i], order[j] = order[j], order[i] end
		for i, v in ipairs(order) do if v == cur then order[1], order[i] = order[i], order[1] break end end
	end
	__TH.Player.order, __TH.Player.pos = order, 1
	for i, v in ipairs(order) do if v == cur then __TH.Player.pos = i break end end
end
function __TH.Player.load(song, skipHistory)
	__TH.Player.token = __TH.Player.token + 1
	local tok = __TH.Player.token
	if __TH.Player.current and not skipHistory then
		table.insert(__TH.Player.history, __TH.Player.current)
		if #__TH.Player.history > 50 then table.remove(__TH.Player.history, 1) end
	end
	__TH.Player.current, __TH.Player.state = song, "loading"
	pcall(function() __TH.sound:Stop() end)
	__TH.emit()
	task.spawn(function()
		local asset, err = __TH.resolveAudio(song)
		if tok ~= __TH.Player.token then return end
		local function fail(why)
			__TH.Player.failures = __TH.Player.failures + 1
			__TH.Player.state = "stopped"; __TH.emit()
			__TH.notify("Playback failed", tostring(song.title) .. " - " .. tostring(why))
			if __TH.Player.failures < 3 then task.defer(__TH.Player.advance, 1, true) end
		end
		if not asset then return fail(err or "no asset") end
		__TH.sound.SoundId = asset
		task.wait()
		local t0 = os.clock()
		while not __TH.sound.IsLoaded and os.clock() - t0 < 12 do
			task.wait(0.1)
			if tok ~= __TH.Player.token then return end
		end
		if not __TH.sound.IsLoaded then return fail("load timeout") end
		__TH.sound.TimePosition = 0
		__TH.sound:Play()
		__TH.Player.failures, __TH.Player.state = 0, "playing"
		__TH.emit()
	end)
	__TH.Player.refreshExternal()
end
function __TH.Player.setQueue(songs, startIdx, ctx)
	if #songs == 0 then return end
	__TH.Player.queue, __TH.Player.ctx, __TH.Player.history = songs, ctx, {}
	__TH.Player.rebuildOrder(startIdx)
	__TH.Player.load(songs[startIdx])
end
function __TH.Player.pickNext()
	local cur = __TH.Player.current
	local pool = {}
	for _, s in ipairs(__TH.Lib.allMySongs()) do if not cur or s.id ~= cur.id then pool[#pool + 1] = s end end
	local ownCount = #pool
	for _, s in ipairs(__TH.Player.external) do
		if s.owner_id ~= __TH.USER_ID and (not cur or s.id ~= cur.id) then pool[#pool + 1] = s end
	end
	local extCount = #pool - ownCount
	return __TH.pickWeighted(pool, function(s) return __TH.songWeight(s.owner_id == __TH.USER_ID, ownCount, extCount) end, math.random)
end
function __TH.Player.advance(dir, auto)
	if not __TH.Player.current then return end
	if auto and __TH.Player.repeatOne then __TH.sound.TimePosition = 0; __TH.sound:Play(); __TH.Player.state = "playing"; __TH.emit() return end
	local n = #__TH.Player.order
	if dir < 0 then
		if __TH.sound.TimePosition > 3 then __TH.sound.TimePosition = 0 return end
		local prev = table.remove(__TH.Player.history)
		if prev then __TH.Player.load(prev, true) return end
		if n > 0 and (__TH.Player.pos > 1 or __TH.Player.repeatPlaylist) then
			__TH.Player.pos = __TH.Player.pos > 1 and __TH.Player.pos - 1 or n
			__TH.Player.load(__TH.Player.queue[__TH.Player.order[__TH.Player.pos]])
		end
		return
	end
	if __TH.Player.repeatPlaylist and n > 0 then
		__TH.Player.pos = __TH.Player.pos % n + 1
		__TH.Player.load(__TH.Player.queue[__TH.Player.order[__TH.Player.pos]]) return
	end
	-- Repeat Playlist OFF: weighted random, own songs favoured (CONFIG.OWN_WEIGHT vs EXTERNAL_WEIGHT)
	local pick = __TH.Player.pickNext()
	if pick then __TH.Player.load(pick) return end
	if __TH.Player.pos < n then __TH.Player.pos = __TH.Player.pos + 1; __TH.Player.load(__TH.Player.queue[__TH.Player.order[__TH.Player.pos]])
	else __TH.Player.state = "stopped"; __TH.emit() end
end
function __TH.Player.toggle()
	if __TH.Player.state == "playing" then __TH.sound:Pause(); __TH.Player.state = "paused"
	elseif __TH.Player.state == "paused" then __TH.sound:Resume(); __TH.Player.state = "playing"
	elseif __TH.Player.current then __TH.Player.load(__TH.Player.current, true) end
	__TH.emit()
end
function __TH.Player.setShuffle(v)
	__TH.Player.shuffle = v
	local idx = __TH.Player.order[__TH.Player.pos]
	if idx then __TH.Player.rebuildOrder(idx) end
	__TH.emit()
end
function __TH.Player.setRepeatOne(v) __TH.Player.repeatOne = v; if v then __TH.Player.repeatPlaylist = false end __TH.emit() end
function __TH.Player.setRepeatPlaylist(v) __TH.Player.repeatPlaylist = v; if v then __TH.Player.repeatOne = false end __TH.emit() end
-- volume is 0-100 in the UI and saved; Sound.Volume is 0-1
function __TH.Player.getVolume()
	local v = tonumber(__TH.data.settings.volume)
	if not v or v ~= v then return 100 end
	return math.clamp(math.floor(v + 0.5), 0, 100)
end
function __TH.Player.setVolume(value)
	local v = tonumber(value)
	if not v or v ~= v then return false end
	__TH.data.settings.volume = math.clamp(math.floor(v + 0.5), 0, 100)
	__TH.sound.Volume = __TH.data.settings.volume / 100
	__TH.saveData()
	return true
end
function __TH.Player.seek(ratio) if __TH.sound.TimeLength > 0 then __TH.sound.TimePosition = math.clamp(ratio, 0, 1) * __TH.sound.TimeLength end end
__TH.track(__TH.sound.Ended:Connect(function() if __TH.Player.state == "playing" then __TH.Player.advance(1, true) end end))

--========================== 11. SHOOTING STARS ==========================
__TH.Stars = {}
function __TH.Stars.stop()
	if __TH.Stars.conn then __TH.Stars.conn:Disconnect(); __TH.Stars.conn = nil end
	if __TH.Stars.layer then for _, c in ipairs(__TH.Stars.layer:GetChildren()) do c:Destroy() end end
end
function __TH.Stars.start(layer)
	__TH.Stars.stop()
	__TH.Stars.layer = layer
	local list, acc, nextSpawn = {}, 0, 0
	__TH.Stars.conn = __TH.RunService.Heartbeat:Connect(function(dt)
		acc = acc + dt
		local size = layer.AbsoluteSize
		if acc >= nextSpawn and #list < 7 and size.X > 0 then
			acc, nextSpawn = 0, 0.35 + math.random() * 0.9
			local ang = math.rad(24 + math.random() * 18)
			local speed = 380 + math.random() * 260
			local f = __TH.new("Frame", { BackgroundColor3 = Color3.fromRGB(255, 236, 190), BorderSizePixel = 0,
				Size = UDim2.fromOffset(60 + math.random() * 50, 2), Rotation = math.deg(ang), ZIndex = 1 }, layer)
			__TH.new("UIGradient", { Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(1, 0) }) }, f)
			list[#list + 1] = { f = f, t = 0, x0 = math.random() * size.X * 0.9, y0 = -10,
				vx = math.cos(ang) * speed, vy = math.sin(ang) * speed, life = (size.Y + 60) / (math.sin(ang) * speed) }
		end
		for i = #list, 1, -1 do
			local s = list[i]
			s.t = s.t + dt
			if s.t >= s.life then s.f:Destroy(); table.remove(list, i)
			else s.f.Position = UDim2.fromOffset(s.x0 + s.vx * s.t, s.y0 + s.vy * s.t) end
		end
	end)
end
__TH.track(__TH.Stars.stop)

--========================== 12. HUB WINDOW ==========================
__TH.MusicUI = {}   -- filled in section 13
__TH.Hub = {}
__TH.WIN_MIN, __TH.WIN_MAX = Vector2.new(280, 210), Vector2.new(900, 760)
__TH.SIDE_W, __TH.SESSION_H, __TH.TITLE_H = __TH.isMobile and 124 or 148, 122, 40

__TH.winShadow = __TH.new("Frame", { Name = "HubShadow", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
	Size = __TH.isMobile and UDim2.fromScale(0.9, 0.86) or UDim2.fromScale(0.5, 0.62), BackgroundColor3 = Color3.fromRGB(52, 66, 128),
	BackgroundTransparency = 0.62, BorderSizePixel = 0, ZIndex = 0 }, __TH.root)
__TH.corner(__TH.winShadow, 20)
__TH.win = __TH.new("Frame", { Name = "Hub", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
	Size = __TH.isMobile and UDim2.fromScale(0.9, 0.86) or UDim2.fromScale(0.5, 0.62), BackgroundColor3 = __TH.C.bg, BorderSizePixel = 0, ZIndex = 1 }, __TH.root)
-- Keep the window inside compact phone/tablet viewports while preserving manual resize on desktop.
__TH.winConstraint = __TH.new("UISizeConstraint", { MinSize = Vector2.new(__TH.WIN_MIN.X, __TH.TITLE_H), MaxSize = __TH.WIN_MAX }, __TH.win)
__TH.corner(__TH.win, 16)
local winOutline = __TH.stroke(__TH.win, __TH.C.gold, 1.7, 0.18)
local outlineGradient = __TH.new("UIGradient", { Color = ColorSequence.new({ ColorSequenceKeypoint.new(0, __TH.C.gold), ColorSequenceKeypoint.new(0.48, __TH.C.crimson), ColorSequenceKeypoint.new(1, __TH.C.gold) }), Rotation = 0 }, winOutline)
local outlineSpin = __TH.TweenService:Create(outlineGradient, TweenInfo.new(9, Enum.EasingStyle.Linear, Enum.EasingDirection.InOut, -1), { Rotation = 360 })
outlineSpin:Play(); __TH.track(function() outlineSpin:Cancel() end)
__TH.cornerAccents(__TH.win)
local ambientLayer = __TH.new("Frame", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ClipsDescendants = true, ZIndex = 0 }, __TH.win)
local orbA = __TH.new("Frame", { BackgroundColor3 = __TH.C.crimson, BackgroundTransparency = 0.82, BorderSizePixel = 0, Position = UDim2.new(-0.12, 0, -0.18, 0), Size = UDim2.fromOffset(210, 210), ZIndex = 0 }, ambientLayer)
local orbB = __TH.new("Frame", { BackgroundColor3 = __TH.C.gold, BackgroundTransparency = 0.87, BorderSizePixel = 0, Position = UDim2.new(0.72, 0, 0.58, 0), Size = UDim2.fromOffset(190, 190), ZIndex = 0 }, ambientLayer)
__TH.corner(orbA, 120); __TH.corner(orbB, 110)
__TH.new("UIGradient", { Rotation = 35, Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.08), NumberSequenceKeypoint.new(1, 0.8) }) }, orbA)
__TH.new("UIGradient", { Rotation = 210, Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.12), NumberSequenceKeypoint.new(1, 0.86) }) }, orbB)
local orbTweenA = __TH.TweenService:Create(orbA, TweenInfo.new(8, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Position = UDim2.new(0.02, 0, -0.05, 0) })
local orbTweenB = __TH.TweenService:Create(orbB, TweenInfo.new(10, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Position = UDim2.new(0.62, 0, 0.42, 0) })
orbTweenA:Play(); orbTweenB:Play()
__TH.track(function() orbTweenA:Cancel(); orbTweenB:Cancel() end)
local shadowSync = function() __TH.winShadow.AnchorPoint = __TH.win.AnchorPoint; __TH.winShadow.Position = __TH.win.Position; __TH.winShadow.Size = __TH.win.Size end
__TH.track(__TH.win:GetPropertyChangedSignal("Position"):Connect(shadowSync))
__TH.track(__TH.win:GetPropertyChangedSignal("Size"):Connect(shadowSync))
local winScale = __TH.new("UIScale", { Scale = 1 }, __TH.win)
local frameInner = __TH.new("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(5, 5), Size = UDim2.new(1, -10, 1, -10), ZIndex = 0 }, __TH.win)
__TH.corner(frameInner, 9); __TH.stroke(frameInner, __TH.C.gold, 1, 0.78)

local titleBar = __TH.new("Frame", { BackgroundColor3 = __TH.C.panel, Size = UDim2.new(1, 0, 0, __TH.TITLE_H), Active = true, ZIndex = 2 }, __TH.win)
__TH.corner(titleBar, 14)
__TH.new("UIGradient", { Rotation = 0, Color = ColorSequence.new(Color3.fromRGB(27, 33, 61), __TH.C.panel) }, titleBar)
__TH.new("Frame", { BackgroundColor3 = __TH.C.gold, BackgroundTransparency = 0.38, BorderSizePixel = 0, Position = UDim2.new(0, 10, 1, -1), Size = UDim2.new(1, -20, 0, 1) }, titleBar)
local logo = __TH.new("Frame", { BackgroundColor3 = __TH.C.crimson, Position = UDim2.fromOffset(10, 7), Size = UDim2.fromOffset(26, 26) }, titleBar)
__TH.corner(logo, 8); __TH.stroke(logo, __TH.C.gold, 1.2, 0.25)
local logoGradient = __TH.new("UIGradient", { Rotation = 35, Color = ColorSequence.new(__TH.C.crimson, __TH.C.gold) }, logo)
local logoSpin = __TH.TweenService:Create(logoGradient, TweenInfo.new(5, Enum.EasingStyle.Linear, Enum.EasingDirection.InOut, -1), { Rotation = 395 })
logoSpin:Play(); __TH.track(function() logoSpin:Cancel() end)
__TH.label(logo, { Text = "乐", Size = 15, Bold = true, Color = __TH.C.gold, Dim = UDim2.fromScale(1, 1), AlignX = Enum.TextXAlignment.Center })
__TH.label(titleBar, { Text = __TH.CONFIG.HUB_TITLE, Size = 15, Bold = true, Pos = UDim2.fromOffset(44, 4), Dim = UDim2.new(1, -170, 0, 18) })
__TH.label(titleBar, { Text = "music · social · cloud", Size = 10, Color = __TH.C.sub, Pos = UDim2.fromOffset(44, 21), Dim = UDim2.new(1, -170, 0, 14) })
__TH.makeDraggable(titleBar, __TH.win)

local body = __TH.new("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(0, __TH.TITLE_H), Size = UDim2.new(1, 0, 1, -__TH.TITLE_H), ClipsDescendants = true }, __TH.win)
local side = __TH.new("Frame", { BackgroundColor3 = __TH.C.panel, BackgroundTransparency = 0.22, Size = UDim2.new(0, __TH.SIDE_W, 1, 0), BorderSizePixel = 0 }, body)
local sideDivider = __TH.new("Frame", { BackgroundColor3 = __TH.C.gold, BackgroundTransparency = 0.48, BorderSizePixel = 0, Position = UDim2.fromOffset(__TH.SIDE_W, 8), Size = UDim2.new(0, 1, 1, -16) }, body)
local main = __TH.new("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(__TH.SIDE_W + 1, 0), Size = UDim2.new(1, -(__TH.SIDE_W + 1), 1, 0) }, body)

local nav = __TH.new("ScrollingFrame", { BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 2, Position = UDim2.fromOffset(6, 8),
	Size = UDim2.new(1, -12, 1, -__TH.SESSION_H - 18), AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new() }, side)
__TH.listLayout(nav, 4)

-- session card (avatar / place / FPS / ping)
local session = __TH.new("Frame", { BackgroundColor3 = __TH.C.row, BackgroundTransparency = 0.2, Position = UDim2.new(0, 6, 1, -__TH.SESSION_H - 6),
	Size = UDim2.new(1, -12, 0, __TH.SESSION_H) }, side)
__TH.corner(session, 10); __TH.stroke(session, __TH.C.gold, 1, 0.7)
local avatar = __TH.new("ImageLabel", { BackgroundColor3 = __TH.C.bg, Image = __TH.Icons.user, Position = UDim2.fromOffset(8, 8), Size = UDim2.fromOffset(30, 30) }, session)
__TH.corner(avatar, 15); __TH.stroke(avatar, __TH.C.crimson, 1.5, 0.2)
__TH.label(session, { Text = __TH.LP.DisplayName, Size = 11, Bold = true, Pos = UDim2.fromOffset(44, 7), Dim = UDim2.new(1, -50, 0, 16) })
__TH.label(session, { Text = "@" .. __TH.LP.Name, Size = 10, Color = __TH.C.sub, Pos = UDim2.fromOffset(44, 23), Dim = UDim2.new(1, -50, 0, 14) })
__TH.ico(session, "map-pin", 14, UDim2.fromOffset(9, 46), __TH.C.yellow)
local placeLbl = __TH.label(session, { Text = game.Name, Size = 11, Bold = true, Pos = UDim2.fromOffset(28, 43), Dim = UDim2.new(1, -34, 0, 16) })
__TH.label(session, { Text = "ID " .. tostring(game.PlaceId), Size = 10, Color = __TH.C.sub, Pos = UDim2.fromOffset(28, 59), Dim = UDim2.new(1, -34, 0, 14) })
local fpsIcon = __TH.ico(session, "gauge", 14, UDim2.fromOffset(9, 80), __TH.C.green)
local fpsLbl = __TH.label(session, { Text = "FPS -", Size = 11, Bold = true, Color = __TH.C.sub, Pos = UDim2.fromOffset(28, 78), Dim = UDim2.new(1, -34, 0, 16) })
local pingIcon = __TH.ico(session, "wifi", 14, UDim2.fromOffset(9, 100), __TH.C.green)
local pingLbl = __TH.label(session, { Text = "Ping -", Size = 11, Bold = true, Color = __TH.C.sub, Pos = UDim2.fromOffset(28, 98), Dim = UDim2.new(1, -34, 0, 16) })
task.spawn(function()
	local ok, url = pcall(__TH.Players.GetUserThumbnailAsync, __TH.Players, __TH.LP.UserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size100x100)
	if ok and url ~= "" and avatar.Parent then avatar.Image = url end
	if game.PlaceId > 0 then
		local ok2, info = pcall(function() return __TH.MarketplaceService:GetProductInfo(game.PlaceId) end)
		if ok2 and info and placeLbl.Parent then placeLbl.Text = info.Name end
	end
end)
local adaptiveTabUI = {}
local function responsiveHub()
	local compact = __TH.win.AbsoluteSize.X < 560
	__TH.SIDE_W = compact and 54 or 148
	side.Size = UDim2.new(0, __TH.SIDE_W, 1, 0)
	sideDivider.Position = UDim2.fromOffset(__TH.SIDE_W, 8)
	main.Position = UDim2.fromOffset(__TH.SIDE_W + 1, 0)
	main.Size = UDim2.new(1, -(__TH.SIDE_W + 1), 1, 0)
	nav.Size = UDim2.new(1, -12, 1, -__TH.SESSION_H - 18)
	session.Visible = not compact and __TH.win.AbsoluteSize.Y >= 330
	for _, item in ipairs(adaptiveTabUI) do
		item.label.Visible = not compact
		item.icon.AnchorPoint = compact and Vector2.new(0.5, 0.5) or Vector2.zero
		item.icon.Position = compact and UDim2.fromScale(0.5, 0.5) or UDim2.fromOffset(10, 9)
	end
end
__TH.win:GetPropertyChangedSignal("AbsoluteSize"):Connect(responsiveHub)
task.defer(responsiveHub)

local pageTitle = __TH.label(main, { Text = "", Size = 19, Bold = true, Pos = UDim2.fromOffset(12, 8), Dim = UDim2.new(1, -24, 0, 26) })
__TH.new("Frame", { BackgroundColor3 = __TH.C.crimson, BorderSizePixel = 0, Position = UDim2.fromOffset(12, 36), Size = UDim2.fromOffset(34, 2) }, main)

-- tabs
local tabs, activeTab = {}, nil
local function standardRow(page, o) -- standard button with faint fingerprint
	local b = __TH.btn(page, { Size = UDim2.new(1, -6, 0, 46), Color = __TH.C.row, Stroke = __TH.C.gold, Callback = o.Callback, Order = o.Order })
	local fp = __TH.ico(b, "fingerprint", 40, UDim2.new(1, -8, 0.5, 0), __TH.C.gold, Vector2.new(1, 0.5))
	fp.ImageTransparency = 0.9; fp.ZIndex = 1
	local left = 12
	if o.Icon then __TH.ico(b, o.Icon, 18, UDim2.fromOffset(12, 14), __TH.C.gold).ZIndex = 2; left = 38 end
	__TH.label(b, { Text = o.Name, Size = 13, Bold = true, Pos = UDim2.fromOffset(left, o.Description and 5 or 14), Dim = UDim2.new(1, -left - 56, 0, 18), Z = 2 })
	if o.Description then __TH.label(b, { Text = o.Description, Size = 11, Color = __TH.C.sub, Pos = UDim2.fromOffset(left, 24), Dim = UDim2.new(1, -left - 56, 0, 16), Z = 2 }) end
	return b
end
local function socialRow(page, o)
	local b = __TH.btn(page, { Size = UDim2.new(1, -6, 0, 52), Color = __TH.C.row, Stroke = __TH.C.crimson })
	local logoImg = __TH.new("ImageLabel", { BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(30, 26),
		Size = UDim2.fromOffset(30, 30), ImageColor3 = Color3.new(1, 1, 1), ZIndex = 2 }, b)
	local builtin = __TH.Icons[o.Icon]
	if builtin then logoImg.Image = builtin; logoImg.ImageColor3 = o.IconColor or __TH.C.text
	else task.spawn(function() local r = __TH.resolveImage(o.Icon); if r and logoImg.Parent then logoImg.Image = r end end) end
	__TH.label(b, { Text = o.Name, Size = 14, Bold = true, Pos = UDim2.fromOffset(56, 0), Dim = UDim2.new(1, -90, 1, 0), Z = 2 })
	__TH.ico(b, "chevron-right", 16, UDim2.new(1, -12, 0.5, 0), __TH.C.sub, Vector2.new(1, 0.5)).ZIndex = 2
	local spinning = false
	b.Activated:Connect(function()
		if spinning then return end
		spinning = true
		logoImg.Rotation = 0
		-- Quart InOut: slow -> fast -> slow
		local t = __TH.tw(logoImg, o.SpinDuration or 0.9, { Rotation = 360 }, Enum.EasingStyle.Quart, Enum.EasingDirection.InOut)
		t.Completed:Once(function()
			logoImg.Rotation = 0; spinning = false
			if o.Callback then local ok, e = pcall(o.Callback); if not ok then __TH.warnf(e) end end
		end)
	end)
	return b
end

function __TH.Hub:AddTab(name, iconName)
	local page = __TH.new("ScrollingFrame", { BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 3, ScrollBarImageColor3 = __TH.C.gold,
		Position = UDim2.fromOffset(12, 46), Size = UDim2.new(1, -20, 1, -54), AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(), Visible = false }, main)
	__TH.listLayout(page, 7)
	local tabBtn = __TH.btn(nav, { Size = UDim2.new(1, -4, 0, 34), Color = __TH.C.panel, Transparency = 0.2, Order = #tabs + 1 })
	local mark = __TH.new("Frame", { BackgroundColor3 = __TH.C.crimson, BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 8), Size = UDim2.fromOffset(3, 18) }, tabBtn)
	__TH.corner(mark, 2)
	local tabIcon = __TH.ico(tabBtn, iconName or "sparkles", 16, UDim2.fromOffset(10, 9), __TH.C.gold)
	local tabLabel = __TH.label(tabBtn, { Text = name, Size = 13, Pos = UDim2.fromOffset(34, 0), Dim = UDim2.new(1, -38, 1, 0) })
	adaptiveTabUI[#adaptiveTabUI + 1] = { icon = tabIcon, label = tabLabel }
	local tab = { Name = name, Page = page, Mark = mark }
	local order = 0
	local function nextOrder() order = order + 1 return order end
	function tab:Select()
		if activeTab == tab then return end
		if activeTab then activeTab.Page.Visible = false; __TH.tw(activeTab.Mark, 0.15, { BackgroundTransparency = 1 }) end
		activeTab = tab
		page.Visible = true; pageTitle.Text = name
		page.Position = UDim2.fromOffset(18, 46)
		__TH.tw(page, 0.25, { Position = UDim2.fromOffset(12, 46) }, Enum.EasingStyle.Quint)
		__TH.tw(mark, 0.15, { BackgroundTransparency = 0 })
	end
	tabBtn.Activated:Connect(function() tab:Select() end)
	function tab:AddButton(o) o.Order = nextOrder(); return standardRow(page, o) end
	function tab:AddSocialButton(o) local r = socialRow(page, o); r.LayoutOrder = nextOrder(); return r end
	function tab:AddNote(text)
		return __TH.label(page, { Text = text, Size = 12, Color = __TH.C.sub, Wrap = true, Dim = UDim2.new(1, -6, 0, 0), Auto = Enum.AutomaticSize.Y, Order = nextOrder() })
	end
	tabs[#tabs + 1] = tab
	if #tabs == 1 then tab:Select() end
	return tab
end

-- window buttons: ^  -  x  (like your Xexro screenshot)
local collapsed, hubVisible = false, true
local chevIcon, pill, grip
local function setCollapsed(v)
	collapsed = v
	if v and __TH.MusicUI and type(__TH.MusicUI.Close) == "function" then __TH.MusicUI.Close() end
	local full = __TH.win.AbsoluteSize.Y
	if v then __TH.win:SetAttribute("fullH", full) end
	body.Visible = not v
	if grip then grip.Visible = not v end
	__TH.toTopLeft(__TH.win)
	if v then __TH.tw(__TH.win, 0.22, { Size = UDim2.fromOffset(__TH.win.AbsoluteSize.X, __TH.TITLE_H) }, Enum.EasingStyle.Quint)
	else __TH.tw(__TH.win, 0.24, { Size = UDim2.fromOffset(__TH.win.AbsoluteSize.X, math.max(__TH.WIN_MIN.Y, __TH.win:GetAttribute("fullH") or 360)) }, Enum.EasingStyle.Quint) end
	__TH.tw(chevIcon, 0.2, { Rotation = v and 180 or 0 })
	if __TH.UpdateCompactPlayer then __TH.UpdateCompactPlayer() end
end
local function setHubVisible(v)
	hubVisible = v
	pill.Visible = not v
	if not v and __TH.MusicUI and type(__TH.MusicUI.Close) == "function" then __TH.MusicUI.Close() end
	if v then
		__TH.win.Visible = true; __TH.winShadow.Visible = true; winScale.Scale = 0.94
		__TH.tw(winScale, 0.22, { Scale = 1 }, Enum.EasingStyle.Back)
	else
		local t = __TH.tw(winScale, 0.16, { Scale = 0.94 }, Enum.EasingStyle.Quint)
		t.Completed:Once(function() if not hubVisible then __TH.win.Visible = false; __TH.winShadow.Visible = false; winScale.Scale = 1 end end)
	end
	if __TH.UpdateCompactPlayer then __TH.UpdateCompactPlayer() end
end
local _, ci = __TH.iconBtn(titleBar, "chevron-up", 28, UDim2.new(1, -100, 0, 6), function() setCollapsed(not collapsed) end, { Radius = 8, Scale = 0.55 })
chevIcon = ci
__TH.iconBtn(titleBar, "minus", 28, UDim2.new(1, -68, 0, 6), function() setHubVisible(false) end, { Radius = 8, Scale = 0.55 })
__TH.iconBtn(titleBar, "x", 28, UDim2.new(1, -36, 0, 6), function() setHubVisible(false) end, { Radius = 8, Scale = 0.55, Color = __TH.C.crimsonDim })

pill = __TH.btn(__TH.root, { Text = __TH.CONFIG.HUB_TITLE .. "  ▾", Size = UDim2.fromOffset(150, 34), Position = UDim2.new(0.5, 0, 0, 10), Anchor = Vector2.new(0.5, 0),
	Color = __TH.C.panel, Stroke = __TH.C.gold, Radius = 17, Z = 25, Callback = function() setHubVisible(true) end })
pill.Visible = false

-- resize handle (bottom-right): mouse + touch
grip = __TH.new("TextButton", { Text = "", AutoButtonColor = false, BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 1),
	Position = UDim2.new(1, -2, 1, -2), Size = UDim2.fromOffset(28, 28), ZIndex = 40 }, __TH.win)
local gi = __TH.ico(grip, "chevron-down", 14, __TH.CENTER, __TH.C.gold, Vector2.new(0.5, 0.5)); gi.Rotation = -45; gi.ZIndex = 41
__TH.makeResizable(grip, __TH.win, __TH.WIN_MIN, __TH.WIN_MAX)

__TH.track(__TH.UIS.InputBegan:Connect(function(i, processed)
	if not processed and i.KeyCode == __TH.CONFIG.TOGGLE_KEY then setHubVisible(not hubVisible) end
end))

--========================== 13. MUSIC UI ==========================
local HEADER_H, MINI_H = 52, 64
local mwin = __TH.new("Frame", { Name = "Music", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
	Size = __TH.isMobile and UDim2.fromScale(0.96, 0.92) or UDim2.fromScale(0.86, 0.86), BackgroundColor3 = __TH.C.bg, BorderSizePixel = 0,
	ClipsDescendants = true, Visible = false, ZIndex = 10 }, __TH.root)
local musicConstraint = __TH.new("UISizeConstraint", { MinSize = Vector2.new(300, 260), MaxSize = Vector2.new(940, 720) }, mwin)
__TH.corner(mwin, 18)
local musicOutline = __TH.stroke(mwin, __TH.C.gold, 1.6, 0.18)
local musicOutlineGradient = __TH.new("UIGradient", { Color = ColorSequence.new({ ColorSequenceKeypoint.new(0, __TH.C.gold), ColorSequenceKeypoint.new(0.5, __TH.C.crimson), ColorSequenceKeypoint.new(1, __TH.C.gold) }), Rotation = 0 }, musicOutline)
local musicOutlineSpin = __TH.TweenService:Create(musicOutlineGradient, TweenInfo.new(11, Enum.EasingStyle.Linear, Enum.EasingDirection.InOut, -1), { Rotation = 360 })
musicOutlineSpin:Play(); __TH.track(function() musicOutlineSpin:Cancel() end)
__TH.new("UIGradient", { Rotation = 110, Color = ColorSequence.new(Color3.fromRGB(17, 30, 54), __TH.C.bg) }, mwin)
local musicScale = __TH.new("UIScale", { Scale = 1 }, mwin)
local function updateViewportLayout()
	local viewport = __TH.root.AbsoluteSize
	local maxW, maxH = math.max(220, viewport.X - 12), math.max(__TH.TITLE_H, viewport.Y - 12)
	local winMinW = math.min(__TH.WIN_MIN.X, math.max(220, viewport.X - 24))
	local winMaxW = math.max(winMinW, math.min(__TH.WIN_MAX.X, maxW))
	local winMaxH = math.max(__TH.TITLE_H, math.min(__TH.WIN_MAX.Y, maxH))
	__TH.winConstraint.MinSize = Vector2.new(winMinW, __TH.TITLE_H)
	__TH.winConstraint.MaxSize = Vector2.new(winMaxW, winMaxH)
	local musicMinW = math.min(300, math.max(220, viewport.X - 24))
	local musicMinH = math.min(260, math.max(200, viewport.Y - 24))
	musicConstraint.MinSize = Vector2.new(musicMinW, musicMinH)
	musicConstraint.MaxSize = Vector2.new(math.max(musicMinW, math.min(940, maxW)), math.max(musicMinH, math.min(720, maxH)))
	musicScale.Scale = math.clamp(viewport.X / 420, 0.76, 1)
	responsiveHub()
end
__TH.track(__TH.root:GetPropertyChangedSignal("AbsoluteSize"):Connect(updateViewportLayout))
task.defer(updateViewportLayout)
local starLayer = __TH.new("Frame", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ClipsDescendants = true, ZIndex = 1 }, mwin)

local header = __TH.new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, HEADER_H), ZIndex = 2 }, mwin)
local views, currentView, lastView = {}, "home", "home"
local showView
local homeBtn = __TH.iconBtn(header, "house", 40, UDim2.fromOffset(12, 6), function() showView("home") end, { Color = __TH.C.text, IconColor = Color3.new(0, 0, 0), Hover = Color3.new(1, 1, 1) })
local globeBtn = __TH.iconBtn(header, "globe", 40, UDim2.fromOffset(58, 6), function() showView("global") end, { Color = __TH.C.row })
__TH.label(header, { Text = "TOXIC / MUSIC", Size = 15, Bold = true, Color = __TH.C.gold, Pos = UDim2.fromOffset(110, 0), Dim = UDim2.new(1, -350, 1, 0) })
local spotifyHeaderBtn = __TH.iconBtn(header, "music-2", 36, UDim2.new(1, -180, 0, 8), function() showView("spotify") end, { Color = Color3.fromRGB(27, 101, 68), Hover = Color3.fromRGB(35, 137, 91), IconColor = Color3.fromRGB(175, 255, 214) })
__TH.iconBtn(header, "x", 36, UDim2.new(1, -48, 0, 8), function() __TH.MusicUI.Close() end, { Color = __TH.C.crimsonDim })
local function modal(titleText)
	local overlay = __TH.new("TextButton", { Text = "", AutoButtonColor = false, BackgroundColor3 = Color3.new(), BackgroundTransparency = 0.4,
		Size = UDim2.fromScale(1, 1), ZIndex = 20 }, mwin)
	local box = __TH.new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = __TH.CENTER, Size = UDim2.new(0.92, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y, BackgroundColor3 = __TH.C.panel, ZIndex = 21 }, overlay)
	__TH.new("UISizeConstraint", { MaxSize = Vector2.new(380, 9999) }, box)
	__TH.corner(box, 12); __TH.stroke(box, __TH.C.gold, 1, 0.4); __TH.pad(box, 14); __TH.listLayout(box, 8)
	__TH.label(box, { Text = titleText, Size = 16, Bold = true, Color = __TH.C.gold, Dim = UDim2.new(1, 0, 0, 22), Z = 22 })
	local function close() overlay:Destroy() end
	local function field(placeholder, default)
		local tb = __TH.new("TextBox", { BackgroundColor3 = __TH.C.row, TextColor3 = __TH.C.text, PlaceholderColor3 = Color3.fromRGB(110, 104, 100), Text = default or "",
			PlaceholderText = placeholder, ClearTextOnFocus = false, Font = Enum.Font.Gotham, TextSize = 13, TextXAlignment = Enum.TextXAlignment.Left,
			Size = UDim2.new(1, 0, 0, 34), ZIndex = 22 }, box)
		__TH.corner(tb, 8); __TH.pad(tb, 10, 0); __TH.stroke(tb, __TH.C.gold, 1, 0.75)
		return tb
	end
	return box, close, field
end
local function segmented(box, a, b, onChange)
	local row = __TH.new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 32), ZIndex = 22 }, box)
	local sel = 1
	local btns = {}
	local function paint() for i, x in ipairs(btns) do x.BackgroundColor3 = i == sel and __TH.C.crimson or __TH.C.row end end
	for i, name in ipairs({ a, b }) do
		btns[i] = __TH.btn(row, { Text = name, Size = UDim2.new(0.5, -3, 1, 0), Position = UDim2.new((i - 1) * 0.5, i == 2 and 3 or 0, 0, 0), Z = 22,
			Callback = function() sel = i; paint(); onChange(i) end, Color = __TH.C.row })
	end
	paint()
	return function() return sel end
end

-- pages
local bodyM = __TH.new("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(0, HEADER_H), Size = UDim2.new(1, 0, 1, -HEADER_H), ZIndex = 2 }, mwin)
local function mkScroll(name)
	local s = __TH.new("ScrollingFrame", { Name = name, BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 3, ScrollBarImageColor3 = __TH.C.gold,
		Position = UDim2.fromOffset(12, 0), Size = UDim2.new(1, -24, 1, 0), AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new(), Visible = false }, bodyM)
	views[name] = s
	return s
end
local function mkGrid(parent, cellH, minW)
	local g = __TH.new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, -6, 0, 0), AutomaticSize = Enum.AutomaticSize.Y }, parent)
	local layout = __TH.new("UIGridLayout", { CellSize = UDim2.new(0.5, -8, 0, cellH), CellPadding = UDim2.fromOffset(8, 8), SortOrder = Enum.SortOrder.LayoutOrder }, g)
	local function upd()
		local cols = math.max(1, math.floor((g.AbsoluteSize.X > 0 and g.AbsoluteSize.X or 400) / minW))
		layout.CellSize = UDim2.new(1 / cols, -8, 0, cellH)
	end
	g:GetPropertyChangedSignal("AbsoluteSize"):Connect(upd); upd()
	return g
end
local function clearChildren(f) for _, c in ipairs(f:GetChildren()) do if c:IsA("GuiObject") then c:Destroy() end end end

local pageHome, pageGlobal, pageSpotify = mkScroll("home"), mkScroll("global"), mkScroll("spotify")
local pagePl = __TH.new("Frame", { Name = "playlist", BackgroundTransparency = 1, Position = UDim2.fromOffset(12, 0), Size = UDim2.new(1, -24, 1, 0), Visible = false }, bodyM)
views.playlist = pagePl
__TH.listLayout(pageHome, 10); __TH.listLayout(pageGlobal, 10); __TH.listLayout(pageSpotify, 12)

-- Spotify Connect uses a server-side OAuth bridge. The Roblox client only keeps a per-install pairing secret.
local SpotifyAPI = {}
local spotifySession = { connection_id = "", connection_secret = "" }
local spotifySessionFile = __TH.ROOT_DIR .. "/spotify_session.json"
local function saveSpotifySession()
	if not __TH.CAP.write then return false end
	__TH.mkdir(__TH.ROOT_DIR)
	local ok = pcall(writefile, spotifySessionFile, __TH.HttpService:JSONEncode(spotifySession))
	return ok
end
local function loadSpotifySession()
	if not (__TH.CAP.write and isfile(spotifySessionFile)) then return end
	local ok, value = pcall(function() return __TH.HttpService:JSONDecode(readfile(spotifySessionFile)) end)
	if ok and type(value) == "table" and type(value.connection_id) == "string" and type(value.connection_secret) == "string" then
		spotifySession.connection_id, spotifySession.connection_secret = value.connection_id, value.connection_secret
	end
end
local function clearSpotifySession()
	spotifySession.connection_id, spotifySession.connection_secret = "", ""
	if __TH.CAP.write then
		if delfile then pcall(delfile, spotifySessionFile)
		else pcall(writefile, spotifySessionFile, "{}") end
	end
end
local function spotifyRequest(action, extra)
	if not __TH.CAP.request then return false, "This executor does not provide request/http_request." end
	if not __TH.validHttps(__TH.CONFIG.SPOTIFY_BRIDGE_URL) then return false, "Set CONFIG.SPOTIFY_BRIDGE_URL to your deployed Supabase Edge Function URL first." end
	local body = { action = action, connection_id = spotifySession.connection_id, connection_secret = spotifySession.connection_secret }
	if type(extra) == "table" then for k, v in pairs(extra) do body[k] = v end end
	local ok, res = pcall(__TH.httpRequest, { Url = __TH.CONFIG.SPOTIFY_BRIDGE_URL, Method = "POST",
		Headers = { ["Content-Type"] = "application/json", ["apikey"] = __TH.CONFIG.SUPABASE_ANON_KEY }, Body = __TH.HttpService:JSONEncode(body) })
	if not ok or type(res) ~= "table" then return false, tostring(res) end
	local status = tonumber(res.StatusCode) or 0
	local good = res.Success
	if good == nil then good = status >= 200 and status < 300 end
	local decoded
	if type(res.Body) == "string" and res.Body ~= "" then
		local parsed, value = pcall(function() return __TH.HttpService:JSONDecode(res.Body) end)
		if parsed then decoded = value end
	end
	if not good then return false, (type(decoded) == "table" and (decoded.error or decoded.message)) or ("Bridge returned HTTP " .. tostring(status)) end
	return true, decoded or {}
end
local function normalizeSpotifyUri(value)
	value = tostring(value or ""):gsub("^%s+", ""):gsub("%s+$", "")
	local kind, id = value:match("^spotify:(track):([%w]+)$")
	if not kind then kind, id = value:match("^spotify:(album):([%w]+)$") end
	if not kind then kind, id = value:match("^spotify:(playlist):([%w]+)$") end
	if not kind then
		local pathKind, pathId = value:match("open%.spotify%.com/([%w]+)/([%w]+)")
		if pathKind and (pathKind == "track" or pathKind == "album" or pathKind == "playlist") then kind, id = pathKind, pathId end
	end
	if not kind or not id then return nil end
	return "spotify:" .. kind .. ":" .. id
end
function SpotifyAPI:Connect()
	local ok, result = spotifyRequest("start")
	if not ok then return false, result end
	if type(result) ~= "table" or type(result.connection_id) ~= "string" or type(result.connection_secret) ~= "string" or type(result.authorize_url) ~= "string" then
		return false, "Bridge returned an invalid connect response."
	end
	spotifySession.connection_id, spotifySession.connection_secret = result.connection_id, result.connection_secret
	result.session_saved = saveSpotifySession()
	result.clipboard_copied = false
	if setclipboard then result.clipboard_copied = pcall(setclipboard, result.authorize_url) end
	return true, result
end
function SpotifyAPI:Status()
	if spotifySession.connection_id == "" then return false, "Spotify is not connected on this device." end
	return spotifyRequest("status")
end
function SpotifyAPI:Play(uri)
	local normalized = normalizeSpotifyUri(uri)
	if not normalized then return false, "Paste a Spotify track, album or playlist link." end
	return spotifyRequest("play", { uri = normalized })
end
function SpotifyAPI:Pause() return spotifyRequest("pause") end
function SpotifyAPI:Next() return spotifyRequest("next") end
function SpotifyAPI:Previous() return spotifyRequest("previous") end
function SpotifyAPI:Disconnect()
	if spotifySession.connection_id ~= "" then spotifyRequest("disconnect") end
	clearSpotifySession()
	return true
end

local openPlaylist  -- forward

-- playlist tile (home / global / storage)
local function playlistTile(parent, pl, o)
	local t = __TH.btn(parent, { Size = UDim2.fromOffset(100, 56), Color = Color3.fromRGB(44, 40, 44), Transparency = 0.1, Callback = function() openPlaylist(pl, o.from) end })
	local cf, img = __TH.coverBox(t, o.compact and 56 or 64, UDim2.new(), nil)
	cf.Size = UDim2.new(0, o.compact and 56 or 64, 1, 0)
	__TH.setImage(img, pl.cover)
	__TH.label(t, { Text = pl.name, Size = 13, Bold = true, Pos = UDim2.fromOffset(72, o.compact and 0 or 8), Dim = UDim2.new(1, -(o.heart and 112 or 80), 0, o.compact and 56 or 22), Z = 3 })
	if not o.compact then
		__TH.label(t, { Text = "by " .. tostring(pl.creator_name or "?") .. (pl.is_public and "" or "  · private"), Size = 11, Color = __TH.C.sub,
			Pos = UDim2.fromOffset(72, 32), Dim = UDim2.new(1, -112, 0, 16), Z = 3 })
	elseif pl.is_public then
		__TH.ico(t, "globe", 14, UDim2.new(1, -22, 0.5, 0), __TH.C.gold, Vector2.new(0, 0.5)).ZIndex = 3
	end
	if o.heart and pl.owner_id ~= __TH.USER_ID then
		local hb, hi = __TH.iconBtn(t, "heart", 34, UDim2.new(1, -40, 0.5, 0), nil, { Color = __TH.C.row, Z = 4, Anchor = Vector2.new(0, 0.5) })
		local function paint() hi.ImageColor3 = __TH.Lib.isLiked(pl.id) and __TH.C.crimson or __TH.C.sub end
		paint()
		hb.Activated:Connect(function()
			task.spawn(function() __TH.Lib.toggleLike(pl); paint(); if o.onLikeChanged then o.onLikeChanged() end end)
		end)
	end
	return t
end

-- HOME
local chips = __TH.new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 34), LayoutOrder = 1 }, pageHome)
__TH.listLayout(chips, 8, Enum.FillDirection.Horizontal)
local function chip(text, active, cb, order)
	return __TH.btn(chips, { Text = text, Size = UDim2.fromOffset(#text * 8 + 28, 32), Radius = 16, Order = order,
		Color = active and Color3.new(1, 1, 1) or Color3.fromRGB(46, 44, 48), TextColor = active and Color3.new(0, 0, 0) or __TH.C.text, Callback = cb })
end
local homeGrid = mkGrid(pageHome, 56, 230)
homeGrid.LayoutOrder = 2
local function refreshHome()
	clearChildren(homeGrid)
	for _, pl in ipairs(__TH.Lib.myPlaylists()) do playlistTile(homeGrid, pl, { compact = true, from = "home" }) end
end

local function uploadDialog()
	local box, close, field = modal("Upload song")
	local srcBox = field("YouTube / Spotify link, mp3/ogg URL, or Roblox Music ID")
	local coverTb = field("Cover: https image link, Image ID or Decal ID (optional)")
	local titleTb = field("Song title (blank only for YouTube / Spotify)")
	local plList, plIdx = __TH.Lib.myPlaylists(), 1
	local plBtn
	plBtn = __TH.btn(box, { Text = "Playlist: " .. plList[1].name .. "   ›", Size = UDim2.new(1, 0, 0, 32), Z = 22, Callback = function()
		plIdx = plIdx % #plList + 1
		plBtn.Text = "Playlist: " .. plList[plIdx].name .. "   ›"
	end })
	local canSave = __TH.CAP.request and __TH.CAP.write and __TH.CAP.asset
	local status = __TH.label(box, { Text = canSave and "Spotify links are matched to YouTube audio." or "This executor lacks request/writefile/getcustomasset: only Roblox Music IDs can be saved.",
		Size = 11, Color = canSave and __TH.C.sub or __TH.C.yellow, Wrap = true, Dim = UDim2.new(1, 0, 0, 0), Auto = Enum.AutomaticSize.Y, Z = 22 })
	local busy, cancelled = false, false
	local function alive() return not cancelled and box:IsDescendantOf(__TH.gui) end
	local row = __TH.new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 34), ZIndex = 22 }, box)
	__TH.btn(row, { Text = "Cancel", Size = UDim2.new(0.5, -4, 1, 0), Z = 22, Callback = function() cancelled = true; close() end })
	__TH.btn(row, { Text = "Save", Size = UDim2.new(0.5, -4, 1, 0), Position = UDim2.new(0.5, 4, 0, 0), Color = __TH.C.crimson, Hover = __TH.C.crimsonDim, Z = 22, Callback = function()
		if busy then return end
		busy = true
		local target = plList[plIdx]
		local source = srcBox.Text:match("^%s*(.-)%s*$")
		local isId = source:match("^%d+$") or source:match("^rbxassetid://%d+$")
		local args = { sourceType = isId and "id" or "url", source = source, cover = coverTb.Text, title = titleTb.Text, playlistId = target.id,
			isCancelled = function() return not alive() end,
			progress = function(text) if alive() then status.Text = text end end }
		task.spawn(function()
			local ok, song, err = pcall(__TH.Lib.addSong, args)
			busy = false
			if not ok then song, err = nil, tostring(song) end
			if not song then
				if alive() then status.Text = tostring(err); status.TextColor3 = __TH.C.yellow; __TH.notify("Cannot save", err) end
				return
			end
			close(); refreshHome(); __TH.notify("Saved", song.title .. " -> " .. target.name)
		end)
	end })
end
local function newPlaylistDialog()
	local box, close, field = modal("New playlist")
	local nameTb = field("Playlist name")
	local coverTb = field("Cover: https image link, Image ID or Decal ID (optional)")
	local row = __TH.new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 28), ZIndex = 22 }, box)
	__TH.label(row, { Text = "New playlists start private. Add a song before publishing.", Size = 11, Color = __TH.C.sub, Wrap = true, Dim = UDim2.new(1, 0, 1, 0), Z = 22 })
	local brow = __TH.new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 34), ZIndex = 22 }, box)
	__TH.btn(brow, { Text = "Cancel", Size = UDim2.new(0.5, -4, 1, 0), Z = 22, Callback = close })
	__TH.btn(brow, { Text = "Create", Size = UDim2.new(0.5, -4, 1, 0), Position = UDim2.new(0.5, 4, 0, 0), Color = __TH.C.crimson, Hover = __TH.C.crimsonDim, Z = 22, Callback = function()
		local pl, err = __TH.Lib.createPlaylist({ name = nameTb.Text, cover = coverTb.Text })
		if not pl then __TH.notify("Cannot create", err) return end
		close(); refreshHome()
	end })
end

-- SPOTIFY CONNECT PAGE
local spotifyHero = __TH.new("Frame", { BackgroundColor3 = Color3.fromRGB(13, 34, 29), Size = UDim2.new(1, -6, 0, 158), LayoutOrder = 1, ClipsDescendants = true }, pageSpotify)
__TH.corner(spotifyHero, 18); __TH.stroke(spotifyHero, Color3.fromRGB(54, 196, 125), 1.2, 0.3)
__TH.new("UIGradient", { Rotation = 18, Color = ColorSequence.new(Color3.fromRGB(20, 91, 61), Color3.fromRGB(12, 24, 34)) }, spotifyHero)
local spotifyHalo = __TH.new("Frame", { BackgroundColor3 = Color3.fromRGB(51, 210, 126), BackgroundTransparency = 0.82, Size = UDim2.fromOffset(150, 150), Position = UDim2.new(1, -72, 0, -54), ZIndex = 1 }, spotifyHero)
__TH.corner(spotifyHalo, 80)
local haloTween = __TH.TweenService:Create(spotifyHalo, TweenInfo.new(3, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Position = UDim2.new(1, -110, 0, -34) })
haloTween:Play(); __TH.track(function() haloTween:Cancel() end)
__TH.label(spotifyHero, { Text = "SPOTIFY CONNECT", Size = 19, Bold = true, Color = Color3.fromRGB(180, 255, 211), Pos = UDim2.fromOffset(18, 18), Dim = UDim2.new(1, -36, 0, 28), Z = 3 })
__TH.label(spotifyHero, { Text = "Control music on your Spotify device from Toxic Hub.", Size = 12, Color = Color3.fromRGB(218, 239, 228), Pos = UDim2.fromOffset(18, 50), Dim = UDim2.new(1, -36, 0, 20), Z = 3 })
local spotifyStatusLabel = __TH.label(spotifyHero, { Text = "● NOT CONNECTED", Size = 12, Bold = true, Color = Color3.fromRGB(255, 212, 143), Pos = UDim2.fromOffset(18, 85), Dim = UDim2.new(1, -36, 0, 18), Z = 3 })
local spotifyNowLabel = __TH.label(spotifyHero, { Text = "Connect your account to see the current track.", Size = 11, Color = Color3.fromRGB(190, 210, 201), Pos = UDim2.fromOffset(18, 108), Dim = UDim2.new(1, -36, 0, 34), Wrap = true, Z = 3 })
local spotifyConnectRow = __TH.new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, -6, 0, 38), LayoutOrder = 2 }, pageSpotify)
__TH.btn(spotifyConnectRow, { Text = "Connect Spotify", Size = UDim2.new(0.5, -5, 1, 0), Color = Color3.fromRGB(28, 145, 85), Hover = Color3.fromRGB(42, 171, 103), TextColor = Color3.new(1, 1, 1), Callback = function()
	task.spawn(function()
		local ok, result = SpotifyAPI:Connect()
		if not ok then spotifyStatusLabel.Text = "● BRIDGE NOT READY"; __TH.notify("Spotify", tostring(result), 6); return end
		spotifyStatusLabel.Text = "● AUTHORIZE IN YOUR BROWSER"
		spotifyNowLabel.Text = "The Spotify sign-in URL was copied. Open it in your browser, approve access, then return and press Check connection."
		if result.clipboard_copied then
			__TH.notify("Spotify sign-in", "Authorization link copied to clipboard.")
		else
			__TH.notify("Spotify sign-in URL", result.authorize_url, 12)
		end
		if not result.session_saved then __TH.notify("Spotify", "This executor cannot save the pairing locally. Keep this session open until you finish.", 6) end
	end)
end })
__TH.btn(spotifyConnectRow, { Text = "Check connection", Size = UDim2.new(0.5, -5, 1, 0), Position = UDim2.new(0.5, 10, 0, 0), Color = __TH.C.row, Callback = function()
	task.spawn(function()
		local ok, result = SpotifyAPI:Status()
		if not ok then spotifyStatusLabel.Text = "● NOT CONNECTED / OFFLINE"; spotifyNowLabel.Text = tostring(result); __TH.notify("Spotify", tostring(result)); return end
		local playing = result.is_playing and "PLAYING" or "CONNECTED"
		spotifyStatusLabel.Text = "● " .. playing .. (result.device_name and (" · " .. result.device_name) or "")
		spotifyNowLabel.Text = result.track and (result.track .. (result.artist and (" — " .. result.artist) or "")) or "Spotify is connected. Start playback on a Spotify device."
	end)
end })
local spotifyInput = __TH.new("TextBox", { BackgroundColor3 = __TH.C.row, TextColor3 = __TH.C.text, PlaceholderColor3 = __TH.C.sub, PlaceholderText = "Paste a Spotify track / album / playlist link", Text = "", ClearTextOnFocus = false,
	Font = Enum.Font.Gotham, TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(1, -6, 0, 40), LayoutOrder = 3 }, pageSpotify)
__TH.corner(spotifyInput, 10); __TH.stroke(spotifyInput, __TH.C.gold, 1, 0.7); __TH.pad(spotifyInput, 12, 0)
__TH.btn(pageSpotify, { Text = "Play on Spotify", Size = UDim2.new(1, -6, 0, 38), Color = Color3.fromRGB(28, 145, 85), Hover = Color3.fromRGB(42, 171, 103), Order = 4, Callback = function()
	task.spawn(function()
		local ok, result = SpotifyAPI:Play(spotifyInput.Text)
		if not ok then __TH.notify("Spotify playback", tostring(result), 6) else __TH.notify("Spotify", "Playback request sent to your active device.") end
	end)
end })
local spotifyControlRow = __TH.new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, -6, 0, 38), LayoutOrder = 5 }, pageSpotify)
__TH.listLayout(spotifyControlRow, 7, Enum.FillDirection.Horizontal)
__TH.btn(spotifyControlRow, { Text = "Previous", Size = UDim2.new(1/3, -5, 1, 0), Callback = function() task.spawn(function() local ok, err = SpotifyAPI:Previous(); if not ok then __TH.notify("Spotify", tostring(err)) end end) end })
__TH.btn(spotifyControlRow, { Text = "Pause", Size = UDim2.new(1/3, -5, 1, 0), Callback = function() task.spawn(function() local ok, err = SpotifyAPI:Pause(); if not ok then __TH.notify("Spotify", tostring(err)) end end) end })
__TH.btn(spotifyControlRow, { Text = "Next", Size = UDim2.new(1/3, -5, 1, 0), Callback = function() task.spawn(function() local ok, err = SpotifyAPI:Next(); if not ok then __TH.notify("Spotify", tostring(err)) end end) end })
__TH.btn(pageSpotify, { Text = "Disconnect this device", Size = UDim2.new(1, -6, 0, 34), Color = __TH.C.crimsonDim, Hover = __TH.C.crimson, Order = 6, Callback = function()
	task.spawn(function() SpotifyAPI:Disconnect(); spotifyStatusLabel.Text = "● DISCONNECTED"; spotifyNowLabel.Text = "This device has been disconnected from Spotify."; __TH.notify("Spotify", "Disconnected.") end)
end })
__TH.label(pageSpotify, { Text = "Note: Spotify playback comes from the Spotify app/device, not Roblox SoundService. Playback controls require Spotify Premium and an active Spotify device. The first connection also requires the Supabase bridge setup.",
	Size = 11, Color = __TH.C.sub, Wrap = true, Dim = UDim2.new(1, -8, 0, 0), Auto = Enum.AutomaticSize.Y, Order = 7 })
if __TH.CONFIG.SPOTIFY_BRIDGE_URL == "" then
	spotifyStatusLabel.Text = "● SETUP REQUIRED"
	spotifyNowLabel.Text = "Set SPOTIFY_BRIDGE_URL after deploying the included Supabase function."
end

chip("All", true, function() end, 1)
chip("Upload", false, uploadDialog, 2)
chip("New playlist", false, newPlaylistDialog, 3)
__TH.iconBtn(header, "upload", 36, UDim2.new(1, -136, 0, 8), uploadDialog, { Color = __TH.C.row })
__TH.iconBtn(header, "plus", 36, UDim2.new(1, -92, 0, 8), newPlaylistDialog, { Color = __TH.C.row })

-- GLOBAL
local searchBar = __TH.new("Frame", { BackgroundColor3 = Color3.fromRGB(36, 34, 38), Size = UDim2.new(1, -6, 0, 44), LayoutOrder = 1 }, pageGlobal)
__TH.corner(searchBar, 22); __TH.stroke(searchBar, __TH.C.gold, 1, 0.75)
__TH.ico(searchBar, "search", 18, UDim2.fromOffset(14, 13), __TH.C.sub)
local searchBox = __TH.new("TextBox", { BackgroundTransparency = 1, Position = UDim2.fromOffset(42, 0), Size = UDim2.new(1, -170, 1, 0), Text = "",
	PlaceholderText = "Search creator or playlist name...", PlaceholderColor3 = Color3.fromRGB(105, 100, 98), TextColor3 = __TH.C.text,
	ClearTextOnFocus = false, Font = Enum.Font.Gotham, TextSize = 14, TextXAlignment = Enum.TextXAlignment.Left }, searchBar)
__TH.new("Frame", { BackgroundColor3 = __TH.C.sub, BackgroundTransparency = 0.6, BorderSizePixel = 0, AnchorPoint = Vector2.new(1, 0.5),
	Position = UDim2.new(1, -108, 0.5, 0), Size = UDim2.fromOffset(1, 24) }, searchBar)
local storageBtn = __TH.btn(searchBar, { Text = "", Size = UDim2.fromOffset(98, 32), Position = UDim2.new(1, -6, 0.5, 0), Anchor = Vector2.new(1, 0.5), Radius = 16, Color = Color3.fromRGB(36, 34, 38) })
__TH.ico(storageBtn, "library", 16, UDim2.fromOffset(10, 8), __TH.C.gold)
__TH.label(storageBtn, { Text = "Storage", Size = 12, Bold = true, Pos = UDim2.fromOffset(32, 0), Dim = UDim2.new(1, -36, 1, 0) })
local globalStatus = __TH.label(pageGlobal, { Text = "Public playlists", Size = 12, Color = __TH.C.sub, Dim = UDim2.new(1, -6, 0, 18), Order = 2 })
local globalGrid = mkGrid(pageGlobal, 64, 300); globalGrid.LayoutOrder = 3
local storageMode, searchToken = false, 0

local function renderPlaylists(rows, status)
	clearChildren(globalGrid)
	globalStatus.Text = status .. ((__TH.Realtime and __TH.Realtime.joined) and " · LIVE" or "")
	for _, pl in ipairs(rows) do
		playlistTile(globalGrid, pl, { from = "global", heart = true, onLikeChanged = function() if storageMode then showView("global", true) end end })
	end
	if #rows == 0 then __TH.label(globalGrid, { Text = "Nothing here yet.", Size = 13, Color = __TH.C.sub }) end
end
local function loadGlobal()
	searchToken = searchToken + 1
	local tok = searchToken
	if storageMode then
		renderPlaylists(__TH.Lib.likedList(), "Storage - liked playlists (cached)")
		if __TH.SBEnabled() then
			task.spawn(function()
				local ok, rows = __TH.Global.likes()
				if tok ~= searchToken or not ok or type(rows) ~= "table" then return end
				for _, r in ipairs(rows) do if type(r.playlists) == "table" then __TH.data.likes[r.playlist_id] = __TH.remotePlaylist(r.playlists) end end
				__TH.saveData(); renderPlaylists(__TH.Lib.likedList(), "Storage - liked playlists")
			end)
		end
		return
	end
	if not __TH.SBEnabled() then
		renderPlaylists({}, __TH.CAP.request and "Supabase not configured (set SUPABASE_URL / SUPABASE_ANON_KEY)" or "Executor has no request()")
		return
	end
	globalStatus.Text = "Loading..."
	task.spawn(function()
		local term = searchBox.Text
		local ok, rows = __TH.Global.search(term)
		if tok ~= searchToken then return end
		if not ok then renderPlaylists({}, "Request failed: " .. tostring(rows)) return end
		renderPlaylists(type(rows) == "table" and rows or {}, term ~= "" and ("Results for \"" .. term .. "\"") or "Public playlists")
	end)
end
searchBox:GetPropertyChangedSignal("Text"):Connect(function()
	if storageMode then return end
	local tok = searchToken + 1; searchToken = tok
	task.delay(0.5, function() if tok == searchToken then loadGlobal() end end)
end)
storageBtn.Activated:Connect(function()
	storageMode = not storageMode
	storageBtn.BackgroundColor3 = storageMode and __TH.C.crimsonDim or Color3.fromRGB(36, 34, 38)
	loadGlobal()
end)

-- PLAYLIST DETAIL
local plHeader = __TH.new("Frame", { BackgroundColor3 = Color3.fromRGB(44, 30, 36), Size = UDim2.new(1, -6, 0, 132) }, pagePl)
__TH.corner(plHeader, 12); __TH.stroke(plHeader, __TH.C.gold, 1, 0.55)
local _, plCover = __TH.coverBox(plHeader, 96, UDim2.fromOffset(12, 12))
local plName = __TH.label(plHeader, { Text = "", Size = 20, Bold = true, Pos = UDim2.fromOffset(120, 10), Dim = UDim2.new(1, -170, 0, 26) })
local plMeta = __TH.label(plHeader, { Text = "", Size = 12, Color = __TH.C.sub, Pos = UDim2.fromOffset(120, 36), Dim = UDim2.new(1, -130, 0, 16) })
__TH.iconBtn(plHeader, "arrow-left", 32, UDim2.new(1, -42, 0, 8), function() showView(lastView) end, { Color = __TH.C.row, Scale = 0.55 })
local plControls = __TH.new("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(120, 62), Size = UDim2.new(1, -130, 0, 62) }, plHeader)
local plSongsList = __TH.new("ScrollingFrame", { BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 3, ScrollBarImageColor3 = __TH.C.gold,
	Position = UDim2.fromOffset(0, 140), Size = UDim2.new(1, 0, 1, -140), AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new() }, pagePl)
__TH.listLayout(plSongsList, 4)
local openState = { pl = nil, songs = {}, mine = false }
local shuffleBtns, repOneBtns, repAllBtns, playIcons = {}, {}, {}, {}

local renderPlaylistView
local function playFrom(idx) __TH.Player.setQueue(openState.songs, idx, openState.pl) end
local function buildControls()
	for _, c in ipairs(plControls:GetChildren()) do c:Destroy() end
	-- drop stale header buttons from the shared toggle lists (index 1 = playlist header, rest belong to the full player)
	local row1 = __TH.new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 34) }, plControls)
	__TH.listLayout(row1, 8, Enum.FillDirection.Horizontal)
	__TH.iconBtn(row1, "play", 34, UDim2.new(), function() if #openState.songs > 0 then playFrom(__TH.Player.shuffle and math.random(#openState.songs) or 1) end end,
		{ Color = __TH.C.crimson, Hover = __TH.C.crimsonDim, Order = 1 })
	local sb = __TH.iconBtn(row1, "shuffle", 34, UDim2.new(), function() __TH.Player.setShuffle(not __TH.Player.shuffle) end, { Order = 2, Scale = 0.5 })
	local r1 = __TH.iconBtn(row1, "repeat-1", 34, UDim2.new(), function() __TH.Player.setRepeatOne(not __TH.Player.repeatOne) end, { Order = 3, Scale = 0.5 })
	local ra = __TH.iconBtn(row1, "repeat", 34, UDim2.new(), function() __TH.Player.setRepeatPlaylist(not __TH.Player.repeatPlaylist) end, { Order = 4, Scale = 0.5 })
	shuffleBtns[1], repOneBtns[1], repAllBtns[1] = sb, r1, ra
	local pl = openState.pl
	if openState.mine then
		local row2 = __TH.new("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 38), Size = UDim2.new(1, 0, 0, 24) }, plControls)
		__TH.listLayout(row2, 8, Enum.FillDirection.Horizontal)
		local sw = __TH.btn(row2, { Text = "", Size = UDim2.fromOffset(44, 22), Radius = 11, Color = pl.is_public and __TH.C.crimson or __TH.C.row, Order = 1 })
		local knob = __TH.new("Frame", { BackgroundColor3 = Color3.new(1, 1, 1), Size = UDim2.fromOffset(16, 16), Position = UDim2.fromOffset(pl.is_public and 25 or 3, 3) }, sw)
		__TH.corner(knob, 8)
		__TH.label(row2, { Text = pl.is_public and "Public" or "Private", Size = 12, Color = __TH.C.sub, Dim = UDim2.fromOffset(60, 22), Order = 2 })
		local busy = false
		sw.Activated:Connect(function()
			if busy then return end
			busy = true
			task.spawn(function()
				local ok, err = __TH.Lib.setPublic(pl, not pl.is_public)
				if not ok then __TH.notify("Public sync", tostring(err)) end
				busy = false
				renderPlaylistView(); refreshHome()
			end)
		end)
		if not pl.system then
			__TH.btn(row2, { Text = "Delete", Size = UDim2.fromOffset(64, 22), Radius = 11, Color = __TH.C.crimsonDim, TextSize = 11, Order = 3, Callback = function()
				if __TH.Lib.deletePlaylist(pl.id) then refreshHome(); showView("home") end
			end })
		end
	elseif pl.owner_id ~= __TH.USER_ID then
		local hb, hi = __TH.iconBtn(row1, "heart", 34, UDim2.new(), nil, { Order = 5 })
		local function paint() hi.ImageColor3 = __TH.Lib.isLiked(pl.id) and __TH.C.crimson or __TH.C.text end
		paint()
		hb.Activated:Connect(function() task.spawn(function() __TH.Lib.toggleLike(pl); paint() end) end)
	end
end
function renderPlaylistView()
	local pl = openState.pl
	if not pl then return end
	plName.Text = pl.name
	plMeta.Text = string.format("by %s · %d songs · %s", tostring(pl.creator_name or "?"), #openState.songs, pl.is_public and "Public" or "Private")
	__TH.setImage(plCover, pl.cover)
	buildControls()
	if __TH.Player.listeners[1] then pcall(__TH.Player.listeners[1]) end -- repaint toggle states on the fresh header buttons
	clearChildren(plSongsList)
	for idx, s in ipairs(openState.songs) do
		local r = __TH.btn(plSongsList, { Size = UDim2.new(1, -6, 0, 50), Color = Color3.fromRGB(36, 33, 37), Order = idx, Callback = function() playFrom(idx) end })
		__TH.label(r, { Text = tostring(idx), Size = 12, Color = __TH.C.sub, Pos = UDim2.fromOffset(6, 0), Dim = UDim2.fromOffset(22, 50), AlignX = Enum.TextXAlignment.Center, Z = 2 })
		local _, img = __TH.coverBox(r, 38, UDim2.fromOffset(32, 6)); __TH.setImage(img, s.cover)
		__TH.label(r, { Text = s.title, Size = 13, Bold = true, Pos = UDim2.fromOffset(78, 6), Dim = UDim2.new(1, -130, 0, 20), Z = 2 })
		__TH.label(r, { Text = s.creator_name or "", Size = 11, Color = __TH.C.sub, Pos = UDim2.fromOffset(78, 26), Dim = UDim2.new(1, -130, 0, 16), Z = 2 })
		if openState.mine then
			local d = __TH.iconBtn(r, "trash", 30, UDim2.new(1, -38, 0.5, 0), nil, { Color = Color3.fromRGB(36, 33, 37), Anchor = Vector2.new(0, 0.5), Z = 3, Scale = 0.55 })
			d.Activated:Connect(function()
				if __TH.Lib.deleteSong(s.id) then openState.songs = __TH.Lib.songsOf(pl.id); renderPlaylistView(); refreshHome() end
			end)
		end
	end
	if #openState.songs == 0 then __TH.label(plSongsList, { Text = "No songs yet.", Size = 13, Color = __TH.C.sub }) end
end
function openPlaylist(pl, from)
	lastView = from or "home"
	openState.pl = pl
	openState.mine = pl.owner_id == __TH.USER_ID
	if openState.mine then
		openState.pl = __TH.Lib.findPlaylist(pl.id) or pl
		openState.songs = __TH.Lib.songsOf(pl.id)
		showView("playlist"); renderPlaylistView()
	else
		openState.songs = {}
		showView("playlist"); renderPlaylistView()
		plMeta.Text = "Loading songs..."
		task.spawn(function()
			local ok, rows = __TH.Global.songs(pl.id)
			if openState.pl ~= pl then return end
			if ok and type(rows) == "table" then openState.songs = rows
			else __TH.notify("Could not load songs", tostring(rows)) end
			renderPlaylistView()
		end)
	end
end


--========================== REALTIME MUSIC LIBRARY ==========================
-- Streams public playlist/song INSERT + UPDATE events over Supabase Realtime.
-- Public rows remain protected by the existing RLS policies. DELETE events are
-- intentionally not subscribed because Realtime cannot apply row filters to DELETE.
__TH.Realtime = {
    socket = nil,
    running = true,
    connected = false,
    joined = false,
    sequence = 1,
    joinStarted = 0,
    lastHeartbeat = 0,
    refreshQueued = false,
    lastError = "",
}

function __TH.RealtimeSend(payload)
    local rt = __TH.Realtime
    if not rt.socket then return false end
    payload.ref = tostring(rt.sequence)
    if payload.event == "phx_join" then payload.join_ref = payload.ref end
    rt.sequence = rt.sequence + 1
    local encoded = __TH.HttpService:JSONEncode(payload)
    local ok = pcall(function() rt.socket:Send(encoded) end)
    if not ok then ok = pcall(function() rt.socket.Send(encoded) end) end
    return ok
end

function __TH.RealtimeHandleMessage(raw)
    local ok, message = pcall(function()
        return __TH.HttpService:JSONDecode(tostring(raw))
    end)
    if not ok or type(message) ~= "table" then return end

    local rt = __TH.Realtime
    local eventName = tostring(message.event or "")
    local payload = type(message.payload) == "table" and message.payload or {}

    if eventName == "phx_reply" then
        if payload.status == "ok" then
            rt.joined = true
            rt.connected = true
            if currentView == "global" then
                globalStatus.Text = tostring(globalStatus.Text):gsub(" · LIVE$", "") .. " · LIVE"
            end
        elseif payload.status == "error" then
            rt.joined = false
            rt.connected = false
            rt.lastError = "Realtime channel join was rejected."
            __TH.warnf(rt.lastError, payload.response)
        end
    elseif eventName == "postgres_changes" then
        local change = type(payload.data) == "table" and payload.data or payload
        __TH.RealtimeScheduleRefresh(tostring(change.table or ""))
    elseif eventName == "system" then
        if payload.status == "error" then
            rt.lastError = tostring(payload.message or "Realtime subscription reported an error.")
            __TH.warnf(rt.lastError)
            rt.joined = false
            rt.connected = false
        end
    elseif eventName == "phx_error" or eventName == "phx_close" then
        rt.joined = false
        rt.connected = false
    end
end

function __TH.RealtimeScheduleRefresh(tableName)
    local rt = __TH.Realtime
    if rt.refreshQueued then return end
    rt.refreshQueued = true
    task.delay(0.35, function()
        rt.refreshQueued = false
        if not rt.running then return end

        if currentView == "global" and not storageMode then
            loadGlobal()
            return
        end

        if currentView == "playlist" and openState.pl and not openState.mine then
            local selected = openState.pl
            task.spawn(function()
                if tableName == "playlists" then
                    local okList, list = __TH.Global.publicPlaylists()
                    if openState.pl ~= selected then return end
                    local found = nil
                    if okList and type(list) == "table" then
                        for _, item in ipairs(list) do
                            if item.id == selected.id then found = item break end
                        end
                    end
                    if not found then
                        showView("global", true)
                        __TH.notify("Music Library", "This playlist is no longer public.")
                        return
                    end
                    openState.pl = found
                end

                local okSongs, rows = __TH.Global.songs(selected.id)
                if not openState.pl or openState.pl.id ~= selected.id then return end
                if okSongs and type(rows) == "table" then
                    openState.songs = rows
                    renderPlaylistView()
                end
            end)
        end
    end)
end

function __TH.RealtimeCreateSocket()
    local api = WebSocket or websocket or (syn and syn.websocket) or (http and http.websocket)
    local connector = nil
    if type(api) == "function" then
        connector = api
    elseif type(api) == "table" then
        connector = api.connect or api.Connect
    end
    if type(connector) ~= "function" then
        return nil, "This executor does not expose a WebSocket API."
    end

    local base = tostring(__TH.CONFIG.SUPABASE_URL or ""):gsub("/+$", "")
    base = base:gsub("^https://", "wss://"):gsub("^http://", "ws://")
    local key = __TH.urlEncode(__TH.CONFIG.SUPABASE_ANON_KEY or "")
    local url = base .. "/realtime/v1/websocket?apikey=" .. key .. "&vsn=1.0.0"

    local ok, socket = pcall(connector, url)
    if (not ok or socket == nil) and type(api) == "table" then
        ok, socket = pcall(connector, api, url)
    end
    if not ok or socket == nil then
        return nil, tostring(socket or "WebSocket connection failed")
    end
    return socket
end

function __TH.RealtimeCloseSocket()
    local rt = __TH.Realtime
    local socket = rt.socket
    rt.socket = nil
    rt.connected = false
    rt.joined = false
    if socket then
        pcall(function() socket:Close() end)
        pcall(function() socket.Close() end)
    end
end

function __TH.RealtimeAttach(socket)
    local okMessage = pcall(function()
        local signal = socket.OnMessage or socket.onmessage
        signal:Connect(function(message)
            __TH.RealtimeHandleMessage(message)
        end)
    end)
    pcall(function()
        local closeSignal = socket.OnClose or socket.onclose
        closeSignal:Connect(function()
            __TH.Realtime.connected = false
            __TH.Realtime.joined = false
        end)
    end)
    return okMessage
end

function __TH.RealtimeJoin()
    return __TH.RealtimeSend({
        topic = "realtime:public:toxic-hub-music-library",
        event = "phx_join",
        payload = {
            config = {
                broadcast = { ack = false, self = false },
                presence = { enabled = false, key = "" },
                private = false,
                postgres_changes = {
                    { event = "INSERT", schema = "public", table = "playlists" },
                    { event = "UPDATE", schema = "public", table = "playlists" },
                    { event = "INSERT", schema = "public", table = "songs" },
                    { event = "UPDATE", schema = "public", table = "songs" },
                },
            },
        },
    })
end

function __TH.RealtimeStart()
    local rt = __TH.Realtime
    if not __TH.SBEnabled() then return end
    rt.running = true

    -- Fallback refresh is used only when the executor has no WebSocket support
    -- or the socket drops. Live WebSocket events remain the primary mechanism.
    task.spawn(function()
        while rt.running do
            task.wait(12)
            if rt.running and not rt.connected then
                if currentView == "global" and not storageMode then
                    loadGlobal()
                elseif currentView == "playlist" and openState.pl and not openState.mine then
                    __TH.RealtimeScheduleRefresh("songs")
                end
            end
        end
    end)

    while rt.running do
        local socket, err = __TH.RealtimeCreateSocket()
        if socket then
            rt.socket = socket
            rt.connected = true
            rt.joined = false
            rt.sequence = 1
            if __TH.RealtimeAttach(socket) then
                if not __TH.RealtimeJoin() then
                    rt.lastError = "Could not send the Realtime join message."
                    rt.connected = false
                else
                    rt.joinStarted = os.clock()
                    rt.lastHeartbeat = rt.joinStarted
                end
                while rt.running and rt.socket == socket and rt.connected do
                    task.wait(1)
                    if not rt.joined and os.clock() - rt.joinStarted > 15 then
                        rt.lastError = "Realtime channel join timed out."
                        rt.connected = false
                    elseif rt.joined and os.clock() - rt.lastHeartbeat >= 20 then
                        local heartbeatOk = __TH.RealtimeSend({
                            topic = "phoenix",
                            event = "heartbeat",
                            payload = {},
                        })
                        rt.lastHeartbeat = os.clock()
                        if not heartbeatOk then rt.connected = false end
                    end
                end
            else
                rt.lastError = "WebSocket API has no OnMessage event."
                rt.connected = false
            end
            __TH.RealtimeCloseSocket()
        else
            rt.lastError = tostring(err)
        end
        if rt.running then task.wait(5) end
    end
end

function __TH.RealtimeStop()
    __TH.Realtime.running = false
    __TH.RealtimeCloseSocket()
end

-- MINI PLAYER + FULL PLAYER
local mini = __TH.new("Frame", { BackgroundColor3 = Color3.fromRGB(40, 26, 32), Position = UDim2.new(0, 10, 1, -MINI_H - 8), Size = UDim2.new(1, -20, 0, MINI_H),
	Active = true, Visible = false, ZIndex = 6 }, mwin)
__TH.corner(mini, 12); __TH.stroke(mini, __TH.C.gold, 1, 0.5)
local miniCoverF, miniCover = __TH.coverBox(mini, 44, UDim2.fromOffset(10, 10)); miniCoverF.ZIndex = 7
local miniTitle = __TH.label(mini, { Text = "", Size = 13, Bold = true, Pos = UDim2.fromOffset(62, 10), Dim = UDim2.new(1, -200, 0, 20), Z = 7 })
local miniSub = __TH.label(mini, { Text = "", Size = 11, Color = __TH.C.sub, Pos = UDim2.fromOffset(62, 31), Dim = UDim2.new(1, -200, 0, 16), Z = 7 })
local miniBar = __TH.new("Frame", { BackgroundColor3 = __TH.C.row, BorderSizePixel = 0, Position = UDim2.new(0, 12, 1, -5), Size = UDim2.new(1, -24, 0, 3), ZIndex = 7 }, mini)
local miniFill = __TH.new("Frame", { BackgroundColor3 = __TH.C.crimson, BorderSizePixel = 0, Size = UDim2.fromScale(0, 1), ZIndex = 8 }, miniBar)
local function transportButtons(parent, size, x0, z)
	local p = __TH.iconBtn(parent, "skip-back", size, UDim2.new(1, x0, 0.5, -2), function() __TH.Player.advance(-1, false) end, { Color = Color3.fromRGB(40, 26, 32), Anchor = Vector2.new(0, 0.5), Z = z, Scale = 0.55 })
	local pl, pli = __TH.iconBtn(parent, "play", size + 4, UDim2.new(1, x0 + size + 4, 0.5, -2), function() __TH.Player.toggle() end, { Color = Color3.new(1, 1, 1), Hover = __TH.C.gold, IconColor = Color3.new(0, 0, 0), Anchor = Vector2.new(0, 0.5), Z = z, Scale = 0.55 })
	local n = __TH.iconBtn(parent, "skip-forward", size, UDim2.new(1, x0 + size * 2 + 12, 0.5, -2), function() __TH.Player.advance(1, false) end, { Color = Color3.fromRGB(40, 26, 32), Anchor = Vector2.new(0, 0.5), Z = z, Scale = 0.55 })
	return p, pl, pli, n
end
local _, _, miniPlayIcon = transportButtons(mini, 32, -128, 7)
playIcons[#playIcons + 1] = miniPlayIcon

local full = __TH.new("Frame", { BackgroundColor3 = __TH.C.bg, Position = UDim2.fromScale(0, 1), Size = UDim2.fromScale(1, 1), Visible = false, Active = true, ZIndex = 12, ClipsDescendants = true }, mwin)
local fullBg = __TH.new("ImageLabel", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ScaleType = Enum.ScaleType.Crop, ImageTransparency = 0.55, ZIndex = 12 }, full)
__TH.new("Frame", { BackgroundColor3 = Color3.new(), BackgroundTransparency = 0.45, BorderSizePixel = 0, Size = UDim2.fromScale(1, 1), ZIndex = 12 }, full)
local fullOpen = false
local function setFull(open)
	if open == fullOpen then return end
	fullOpen = open
	if open then
		full.Visible = true
		__TH.tw(full, 0.32, { Position = UDim2.fromScale(0, 0) }, Enum.EasingStyle.Quint)
	else
		local t = __TH.tw(full, 0.28, { Position = UDim2.fromScale(0, 1) }, Enum.EasingStyle.Quint)
		t.Completed:Once(function() if not fullOpen then full.Visible = false end end)
	end
end
__TH.iconBtn(full, "chevron-down", 36, UDim2.fromOffset(12, 10), function() setFull(false) end, { Color = __TH.C.row, Z = 14, Transparency = 0.3 })
__TH.label(full, { Text = "Now playing", Size = 13, Bold = true, Color = __TH.C.gold, Pos = UDim2.fromOffset(0, 10), Dim = UDim2.new(1, 0, 0, 36), AlignX = Enum.TextXAlignment.Center, Z = 13 })
local fullCoverF, fullCover = __TH.coverBox(full, 200, UDim2.new(0.5, 0, 0, 58), Vector2.new(0.5, 0)); fullCoverF.ZIndex = 13
local fullTitle = __TH.label(full, { Text = "", Size = 20, Bold = true, Anchor = Vector2.new(0, 1), Pos = UDim2.new(0, 22, 1, -180), Dim = UDim2.new(1, -44, 0, 28), Z = 13 })
local fullSub = __TH.label(full, { Text = "", Size = 13, Color = __TH.C.sub, Anchor = Vector2.new(0, 1), Pos = UDim2.new(0, 22, 1, -156), Dim = UDim2.new(1, -44, 0, 20), Z = 13 })
local fullTrack = __TH.new("Frame", { BackgroundColor3 = __TH.C.row, BorderSizePixel = 0, AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 22, 1, -132), Size = UDim2.new(1, -44, 0, 5), ZIndex = 13 }, full)
__TH.corner(fullTrack, 3)
local fullFill = __TH.new("Frame", { BackgroundColor3 = __TH.C.crimson, BorderSizePixel = 0, Size = UDim2.fromScale(0, 1), ZIndex = 14 }, fullTrack); __TH.corner(fullFill, 3)
local fullKnob = __TH.new("Frame", { BackgroundColor3 = Color3.new(1, 1, 1), AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0, 0.5), Size = UDim2.fromOffset(12, 12), ZIndex = 15 }, fullTrack); __TH.corner(fullKnob, 6)
local fullHit = __TH.new("TextButton", { Text = "", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 0, 0.5, 0), Size = UDim2.new(1, 0, 0, 26), ZIndex = 16, AutoButtonColor = false }, fullTrack)
local tCur = __TH.label(full, { Text = "0:00", Size = 11, Color = __TH.C.sub, Anchor = Vector2.new(0, 1), Pos = UDim2.new(0, 22, 1, -118), Dim = UDim2.fromOffset(60, 16), Z = 13 })
local tEnd = __TH.label(full, { Text = "0:00", Size = 11, Color = __TH.C.sub, Anchor = Vector2.new(1, 1), Pos = UDim2.new(1, -22, 1, -118), Dim = UDim2.fromOffset(60, 16), AlignX = Enum.TextXAlignment.Right, Z = 13 })
local scrubbing = false
local function bindSeek(hit, trackF, onVisual)
	local active
	local function ratioOf(i) local w = trackF.AbsoluteSize.X; return w > 0 and math.clamp((i.Position.X - trackF.AbsolutePosition.X) / w, 0, 1) or 0 end
	hit.InputBegan:Connect(function(i) if __TH.isPointer(i) then active = i; scrubbing = true; onVisual(ratioOf(i)) end end)
	__TH.track(__TH.UIS.InputChanged:Connect(function(i) if active and __TH.isMove(i, active) then onVisual(ratioOf(i)) end end))
	__TH.track(__TH.UIS.InputEnded:Connect(function(i) if i == active then active = nil; scrubbing = false; __TH.Player.seek(ratioOf(i)) end end))
end
bindSeek(fullHit, fullTrack, function(r) fullFill.Size = UDim2.fromScale(r, 1); fullKnob.Position = UDim2.fromScale(r, 0.5) end)

local ctl = __TH.new("Frame", { BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -22), Size = UDim2.new(1, -30, 0, 52), ZIndex = 13 }, full)
local ctlScale = __TH.new("UIScale", { Scale = 1 }, ctl)
__TH.listLayout(ctl, 7, Enum.FillDirection.Horizontal, Enum.HorizontalAlignment.Center)
local fShuffle = __TH.iconBtn(ctl, "shuffle", 40, UDim2.new(), function() __TH.Player.setShuffle(not __TH.Player.shuffle) end, { Color = __TH.C.row, Transparency = 0.3, Order = 2, Z = 14, Scale = 0.5 })
__TH.iconBtn(ctl, "skip-back", 40, UDim2.new(), function() __TH.Player.advance(-1, false) end, { Color = __TH.C.row, Transparency = 0.3, Order = 3, Z = 14, Scale = 0.5 })
local _, fPlayIcon = __TH.iconBtn(ctl, "play", 52, UDim2.new(), function() __TH.Player.toggle() end, { Color = Color3.new(1, 1, 1), Hover = __TH.C.gold, IconColor = Color3.new(0, 0, 0), Order = 4, Z = 14, Scale = 0.5 })
__TH.iconBtn(ctl, "skip-forward", 40, UDim2.new(), function() __TH.Player.advance(1, false) end, { Color = __TH.C.row, Transparency = 0.3, Order = 5, Z = 14, Scale = 0.5 })
local fRepAll = __TH.iconBtn(ctl, "repeat", 40, UDim2.new(), function() __TH.Player.setRepeatPlaylist(not __TH.Player.repeatPlaylist) end, { Color = __TH.C.row, Transparency = 0.3, Order = 6, Z = 14, Scale = 0.5 })
local fRepOne = __TH.iconBtn(ctl, "repeat-1", 40, UDim2.new(), function() __TH.Player.setRepeatOne(not __TH.Player.repeatOne) end, { Color = __TH.C.row, Transparency = 0.3, Order = 7, Z = 14, Scale = 0.5 })
playIcons[#playIcons + 1] = fPlayIcon
shuffleBtns[#shuffleBtns + 1] = fShuffle; repAllBtns[#repAllBtns + 1] = fRepAll; repOneBtns[#repOneBtns + 1] = fRepOne
do -- volume row: speaker = mute, drag the bar, or type 0-100
	local row = __TH.new("Frame", { BackgroundTransparency = 1, AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 16, 1, -82), Size = UDim2.new(1, -32, 0, 28), ZIndex = 13 }, full)
	local track = __TH.new("Frame", { BackgroundColor3 = __TH.C.row, BorderSizePixel = 0, AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 40, 0.5, 0), Size = UDim2.new(1, -96, 0, 5), ZIndex = 13 }, row)
	__TH.corner(track, 3)
	local fill = __TH.new("Frame", { BackgroundColor3 = __TH.C.crimson, BorderSizePixel = 0, Size = UDim2.fromScale(1, 1), ZIndex = 14 }, track); __TH.corner(fill, 3)
	local knob = __TH.new("Frame", { BackgroundColor3 = Color3.new(1, 1, 1), AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(1, 0.5), Size = UDim2.fromOffset(12, 12), ZIndex = 15 }, track); __TH.corner(knob, 6)
	local hit = __TH.new("TextButton", { Text = "", BackgroundTransparency = 1, AutoButtonColor = false, AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.fromScale(0, 0.5), Size = UDim2.new(1, 0, 0, 26), ZIndex = 16 }, track)
	local box = __TH.new("TextBox", { BackgroundColor3 = __TH.C.row, TextColor3 = __TH.C.text, Font = Enum.Font.GothamBold, TextSize = 12, ClearTextOnFocus = false,
		AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, 0, 0.5, 0), Size = UDim2.fromOffset(44, 24), ZIndex = 14 }, row)
	__TH.corner(box, 6)
	local icon
	local lastAudible = 100
	local function paint()
		local v = __TH.Player.getVolume()
		if v > 0 then lastAudible = v end
		fill.Size = UDim2.fromScale(v / 100, 1); knob.Position = UDim2.fromScale(v / 100, 0.5)
		box.Text = tostring(v)
		icon.Image = __TH.Icons[v == 0 and "volume-x" or v <= 50 and "volume-1" or "volume-2"]
	end
	local function set(v) __TH.Player.setVolume(v); paint() end
	_, icon = __TH.iconBtn(row, "volume-2", 28, UDim2.new(0, 0, 0, 0), function()
		set(__TH.Player.getVolume() > 0 and 0 or lastAudible)
	end, { Color = __TH.C.row, Transparency = 0.3, Z = 14, Scale = 0.55 })
	local active
	local function drag(i)
		local w = track.AbsoluteSize.X
		if w > 0 then set(math.clamp((i.Position.X - track.AbsolutePosition.X) / w, 0, 1) * 100) end
	end
	hit.InputBegan:Connect(function(i) if __TH.isPointer(i) then active = i; drag(i) end end)
	__TH.track(__TH.UIS.InputChanged:Connect(function(i) if active and __TH.isMove(i, active) then drag(i) end end))
	__TH.track(__TH.UIS.InputEnded:Connect(function(i) if i == active then active = nil end end))
	box.FocusLost:Connect(function() set(box.Text) end) -- non-numbers are ignored and repainted
	__TH.track(function() active = nil end)
	table.insert(__TH.Player.listeners, paint) -- keeps the row right when set through the API
	paint()
end

local function layoutFull()
	local sz = full.AbsoluteSize
	local s = math.clamp(math.min(sz.X * 0.55, sz.Y - 344), 0, 300)
	fullCoverF.Visible = s >= 80
	fullCoverF.Size = UDim2.fromOffset(s, s)
	ctlScale.Scale = math.clamp((sz.X - 26) / 360, 0.68, 1)
end
full:GetPropertyChangedSignal("AbsoluteSize"):Connect(layoutFull); layoutFull()

-- gestures: swipe up on mini / tap -> expand ; swipe down on full -> collapse
local function gesture(f, onUp, onDown, onTap)
	local active, y0, fired
	f.InputBegan:Connect(function(i) if __TH.isPointer(i) then active, y0, fired = i, i.Position.Y, false end end)
	__TH.track(__TH.UIS.InputChanged:Connect(function(i)
		if active and __TH.isMove(i, active) and not fired then
			local dy = i.Position.Y - y0
			if dy < -30 and onUp then fired = true; onUp() elseif dy > 60 and onDown then fired = true; onDown() end
		end
	end))
	__TH.track(__TH.UIS.InputEnded:Connect(function(i)
		if i == active then
			if not fired and onTap and math.abs(i.Position.Y - y0) < 6 then onTap() end
			active = nil
		end
	end))
end
gesture(mini, function() setFull(true) end, nil, function() setFull(true) end)
gesture(full, nil, function() setFull(false) end, nil)

local function relayout()
	bodyM.Size = UDim2.new(1, 0, 1, -HEADER_H - (mini.Visible and MINI_H + 14 or 0))
end
local function paintToggle(b, on) b.BackgroundColor3 = on and __TH.C.crimson or __TH.C.row; b.BackgroundTransparency = on and 0 or 0.3 end

-- Compact floating player: stays visible when the music window is closed.
__TH.CompactPlayer = {}
__TH.CompactPlayer.manualState = "auto" -- auto = show when Music UI closes; shown/hidden = user override
__TH.CompactPlayer.card = __TH.new("Frame", {
	Name = "CompactMusicPlayer", AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -18, 1, -18),
	Size = UDim2.fromOffset(304, 204), BackgroundColor3 = Color3.fromRGB(7, 10, 16),
	BorderSizePixel = 0, ClipsDescendants = true, Visible = false, ZIndex = 70,
}, __TH.root)
__TH.corner(__TH.CompactPlayer.card, 18)
__TH.stroke(__TH.CompactPlayer.card, __TH.C.gold, 1.2, 0.22)
-- Keep the user's chosen size when the viewport changes; only clamp if it no longer fits.
local compactMinSize = Vector2.new(220, 188)
local compactMaxSize = Vector2.new(560, 460)
__TH.CompactPlayer.card.Size = UDim2.fromOffset(
	math.max(compactMinSize.X, math.min(304, __TH.root.AbsoluteSize.X - 24)),
	204
)
local function clampCompactPlayerToViewport()
	local viewport = __TH.root.AbsoluteSize
	local maxW = math.max(compactMinSize.X, math.min(compactMaxSize.X, viewport.X - 16))
	local maxH = math.max(compactMinSize.Y, math.min(compactMaxSize.Y, viewport.Y - 16))
	local current = __TH.CompactPlayer.card.AbsoluteSize
	local w = math.clamp(current.X, math.min(compactMinSize.X, maxW), maxW)
	local h = math.clamp(current.Y, math.min(compactMinSize.Y, maxH), maxH)
	__TH.CompactPlayer.card.Size = UDim2.fromOffset(w, h)
	local p = __TH.CompactPlayer.card.Position
	if __TH.CompactPlayer.card.AnchorPoint == Vector2.zero then
		local maxX = math.max(0, viewport.X - w)
		local maxY = math.max(0, viewport.Y - h)
		__TH.CompactPlayer.card.Position = UDim2.fromOffset(math.clamp(p.X.Offset, 0, maxX), math.clamp(p.Y.Offset, 0, maxY))
	end
end
__TH.track(__TH.root:GetPropertyChangedSignal("AbsoluteSize"):Connect(clampCompactPlayerToViewport))
__TH.CompactPlayer.artArea = __TH.new("Frame", {
	BackgroundColor3 = Color3.fromRGB(13, 19, 29), BorderSizePixel = 0,
	Position = UDim2.fromOffset(0, 0), Size = UDim2.new(1, 0, 0, 112),
	Active = true, ClipsDescendants = true, ZIndex = 71,
}, __TH.CompactPlayer.card)
__TH.corner(__TH.CompactPlayer.artArea, 18)
__TH.CompactPlayer.art = __TH.new("ImageLabel", {
	BackgroundTransparency = 1, Position = UDim2.fromScale(0, 0), Size = UDim2.fromScale(1, 1),
	ScaleType = Enum.ScaleType.Crop, Image = "", ZIndex = 71,
}, __TH.CompactPlayer.artArea)
__TH.corner(__TH.CompactPlayer.art, 18)
__TH.CompactPlayer.tint = __TH.new("Frame", {
	BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 0.66,
	BorderSizePixel = 0, Size = UDim2.fromScale(1, 1), ZIndex = 72,
}, __TH.CompactPlayer.artArea)
__TH.corner(__TH.CompactPlayer.tint, 18)
__TH.CompactPlayer.dragSurface = __TH.new("TextButton", {
	Name = "MiniPlayerDragSurface", Text = "", AutoButtonColor = false,
	BackgroundTransparency = 1, BorderSizePixel = 0,
	Position = UDim2.fromScale(0, 0), Size = UDim2.fromScale(1, 1),
	Active = true, ZIndex = 73,
}, __TH.CompactPlayer.artArea)
__TH.CompactPlayer.placeholder = __TH.ico(__TH.CompactPlayer.artArea, "music", 34, __TH.CENTER, Color3.fromRGB(225, 242, 255), Vector2.new(0.5, 0.5))
__TH.CompactPlayer.placeholder.ZIndex = 74
__TH.CompactPlayer.art:GetPropertyChangedSignal("Image"):Connect(function()
	__TH.CompactPlayer.placeholder.Visible = __TH.CompactPlayer.art.Image == ""
end)
__TH.CompactPlayer.controls = __TH.new("Frame", {
	BackgroundColor3 = Color3.fromRGB(0, 0, 0), BackgroundTransparency = 0.36,
	BorderSizePixel = 0, Size = UDim2.fromScale(1, 1), Visible = false, ZIndex = 75,
}, __TH.CompactPlayer.artArea)
__TH.corner(__TH.CompactPlayer.controls, 18)
__TH.CompactPlayer.prevButton, __TH.CompactPlayer.prevIcon = __TH.iconBtn(__TH.CompactPlayer.controls, "skip-back", 38,
	UDim2.new(0.5, -66, 0.5, 0), function() __TH.Player.advance(-1, false) end,
	{ Anchor = Vector2.new(0.5, 0.5), Color = Color3.fromRGB(14, 20, 30), Hover = __TH.C.rowHover, Z = 76, Scale = 0.55 })
__TH.CompactPlayer.prevIcon.ZIndex = 77
__TH.CompactPlayer.playButton, __TH.CompactPlayer.playIcon = __TH.iconBtn(__TH.CompactPlayer.controls, "play", 48,
	UDim2.new(0.5, 0, 0.5, 0), function() __TH.Player.toggle() end,
	{ Anchor = Vector2.new(0.5, 0.5), Color = Color3.fromRGB(245, 249, 255), Hover = __TH.C.gold, IconColor = Color3.fromRGB(5, 10, 18), Z = 76, Scale = 0.56 })
__TH.CompactPlayer.playIcon.ZIndex = 77
__TH.CompactPlayer.nextButton, __TH.CompactPlayer.nextIcon = __TH.iconBtn(__TH.CompactPlayer.controls, "skip-forward", 38,
	UDim2.new(0.5, 66, 0.5, 0), function() __TH.Player.advance(1, false) end,
	{ Anchor = Vector2.new(0.5, 0.5), Color = Color3.fromRGB(14, 20, 30), Hover = __TH.C.rowHover, Z = 76, Scale = 0.55 })
__TH.CompactPlayer.nextIcon.ZIndex = 77
__TH.CompactPlayer.openMusicButton, __TH.CompactPlayer.openMusicIcon = __TH.iconBtn(__TH.CompactPlayer.controls, "music-2", 28,
	UDim2.new(1, -76, 0, 8), function() __TH.MusicUI.Open() end,
	{ Anchor = Vector2.new(1, 0), Color = Color3.fromRGB(14, 20, 30), Hover = __TH.C.rowHover, Z = 76, Scale = 0.5 })
__TH.CompactPlayer.openMusicIcon.ZIndex = 77
__TH.CompactPlayer.openHubButton, __TH.CompactPlayer.openHubIcon = __TH.iconBtn(__TH.CompactPlayer.controls, "house", 28,
	UDim2.new(1, -42, 0, 8), function() setHubVisible(true) end,
	{ Anchor = Vector2.new(1, 0), Color = Color3.fromRGB(14, 20, 30), Hover = __TH.C.rowHover, Z = 76, Scale = 0.5 })
__TH.CompactPlayer.openHubIcon.ZIndex = 77
__TH.CompactPlayer.hideButton, __TH.CompactPlayer.hideIcon = __TH.iconBtn(__TH.CompactPlayer.controls, "x", 28,
	UDim2.new(1, -8, 0, 8), function()
		__TH.CompactPlayer.manualState = "hidden"
		if __TH.UpdateCompactPlayer then __TH.UpdateCompactPlayer() end
	end,
	{ Anchor = Vector2.new(1, 0), Color = __TH.C.crimsonDim, Hover = __TH.C.red, Z = 76, Scale = 0.5 })
__TH.CompactPlayer.hideIcon.ZIndex = 77
__TH.CompactPlayer.title = __TH.label(__TH.CompactPlayer.card, {
	Text = "", Size = 13, Bold = true, Pos = UDim2.fromOffset(12, 117),
	Dim = UDim2.new(1, -24, 0, 19), Z = 76,
})
__TH.CompactPlayer.artist = __TH.label(__TH.CompactPlayer.card, {
	Text = "", Size = 11, Color = __TH.C.sub, Pos = UDim2.fromOffset(12, 137),
	Dim = UDim2.new(1, -24, 0, 16), Z = 76,
})
__TH.CompactPlayer.timeCurrent = __TH.label(__TH.CompactPlayer.card, {
	Text = "0:00", Size = 10, Color = __TH.C.sub, Pos = UDim2.fromOffset(12, 158),
	Dim = UDim2.fromOffset(48, 13), Z = 76,
})
__TH.CompactPlayer.timeTotal = __TH.label(__TH.CompactPlayer.card, {
	Text = "0:00", Size = 10, Color = __TH.C.sub, Anchor = Vector2.new(1, 0),
	Pos = UDim2.new(1, -12, 0, 158), Dim = UDim2.fromOffset(48, 13),
	AlignX = Enum.TextXAlignment.Right, Z = 76,
})
__TH.CompactPlayer.progressTrack = __TH.new("Frame", {
	BackgroundColor3 = Color3.fromRGB(48, 57, 70), BorderSizePixel = 0,
	Position = UDim2.fromOffset(12, 177), Size = UDim2.new(1, -24, 0, 3), ZIndex = 76,
}, __TH.CompactPlayer.card)
__TH.corner(__TH.CompactPlayer.progressTrack, 2)
__TH.CompactPlayer.progressFill = __TH.new("Frame", {
	BackgroundColor3 = __TH.C.gold, BorderSizePixel = 0,
	Size = UDim2.fromScale(0, 1), ZIndex = 77,
}, __TH.CompactPlayer.progressTrack)
__TH.corner(__TH.CompactPlayer.progressFill, 2)

-- Resize grip: drag the bottom-right corner to resize the mini player.
__TH.CompactPlayer.resizeGrip = __TH.new("TextButton", {
	Name = "ResizeGrip", Text = "", AutoButtonColor = false,
	BackgroundColor3 = Color3.fromRGB(18, 27, 40), BackgroundTransparency = 0.12,
	AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -3, 1, -3),
	Size = UDim2.fromOffset(22, 22), ZIndex = 80,
}, __TH.CompactPlayer.card)
__TH.corner(__TH.CompactPlayer.resizeGrip, 10)
__TH.stroke(__TH.CompactPlayer.resizeGrip, __TH.C.gold, 1, 0.45)
local resizeMark = __TH.ico(__TH.CompactPlayer.resizeGrip, "chevron-down", 13, __TH.CENTER, __TH.C.gold, Vector2.new(0.5, 0.5))
resizeMark.Rotation = -45
resizeMark.ZIndex = 81
__TH.makeResizable(__TH.CompactPlayer.resizeGrip, __TH.CompactPlayer.card, compactMinSize, compactMaxSize)

-- Drag from the cover surface. The hover controls render above this surface,
-- so clicking Previous / Play / Next / window buttons will not start a drag.
__TH.makeDraggable(__TH.CompactPlayer.dragSurface, __TH.CompactPlayer.card)

-- Reflow the artwork and track details as the card changes size.
local function layoutCompactPlayer()
	local size = __TH.CompactPlayer.card.AbsoluteSize
	local artHeight = math.clamp(math.floor(size.Y * 0.54), 96, math.max(96, size.Y - 82))
	__TH.CompactPlayer.artArea.Size = UDim2.new(1, 0, 0, artHeight)
	if __TH.CompactPlayer.title then __TH.CompactPlayer.title.Position = UDim2.fromOffset(12, artHeight + 5) end
	if __TH.CompactPlayer.artist then __TH.CompactPlayer.artist.Position = UDim2.fromOffset(12, artHeight + 24) end
	if __TH.CompactPlayer.timeCurrent then __TH.CompactPlayer.timeCurrent.Position = UDim2.fromOffset(12, artHeight + 45) end
	if __TH.CompactPlayer.timeTotal then __TH.CompactPlayer.timeTotal.Position = UDim2.new(1, -12, 0, artHeight + 45) end
	if __TH.CompactPlayer.progressTrack then __TH.CompactPlayer.progressTrack.Position = UDim2.fromOffset(12, artHeight + 64) end
	if __TH.CompactPlayer.resizeGrip then __TH.CompactPlayer.resizeGrip.Position = UDim2.new(1, -3, 1, -3) end
end
__TH.CompactPlayer.card:GetPropertyChangedSignal("AbsoluteSize"):Connect(layoutCompactPlayer)

function __TH.setCompactHover(visible)
	__TH.CompactPlayer.controls.Visible = visible
	__TH.tw(__TH.CompactPlayer.tint, 0.12, { BackgroundTransparency = visible and 0.38 or 0.66 })
end
__TH.CompactPlayer.dragSurface.MouseEnter:Connect(function() __TH.setCompactHover(true) end)
__TH.CompactPlayer.dragSurface.MouseLeave:Connect(function()
	if not __TH.UIS.TouchEnabled then __TH.setCompactHover(false) end
end)
__TH.CompactPlayer.dragSurface.InputBegan:Connect(function(i)
	if i.UserInputType == Enum.UserInputType.Touch then
		__TH.setCompactHover(not __TH.CompactPlayer.controls.Visible)
	end
end)

local function syncPlayerUI()
	local s = __TH.Player.current
	mini.Visible = s ~= nil
	if not s and fullOpen then setFull(false) end
	relayout()
	if s then
		miniTitle.Text, miniSub.Text = s.title, s.creator_name or ""
		fullTitle.Text, fullSub.Text = s.title, s.creator_name or ""
		__TH.setImage(miniCover, s.cover); __TH.setImage(fullCover, s.cover); __TH.setImage(fullBg, s.cover)
		if __TH.CompactPlayer.lastSongId ~= s.id then
			__TH.CompactPlayer.lastSongId = s.id
			__TH.setImage(__TH.CompactPlayer.art, s.cover)
			__TH.CompactPlayer.title.Text = tostring(s.title or "Unknown track")
			__TH.CompactPlayer.artist.Text = tostring(s.creator_name or "")
			__TH.setCompactHover(false)
		end
	else
		__TH.CompactPlayer.lastSongId = nil
		__TH.CompactPlayer.title.Text = ""
		__TH.CompactPlayer.artist.Text = ""
		__TH.CompactPlayer.art.Image = ""
	end
	local manualState = __TH.CompactPlayer.manualState or "auto"
	local showCompact = s ~= nil and (manualState == "shown" or (manualState == "auto" and not mwin.Visible))
	__TH.CompactPlayer.card.Visible = showCompact
	if pill then pill.Visible = not hubVisible and s == nil end
	if __TH.floatBtn then __TH.floatBtn.Visible = not showCompact end
	local img = __TH.Icons[__TH.Player.state == "playing" and "pause" or "play"]
	for _, i in ipairs(playIcons) do i.Image = img end
	__TH.CompactPlayer.playIcon.Image = img
	for _, b in ipairs(shuffleBtns) do if b.Parent then paintToggle(b, __TH.Player.shuffle) end end
	for _, b in ipairs(repOneBtns) do if b.Parent then paintToggle(b, __TH.Player.repeatOne) end end
	for _, b in ipairs(repAllBtns) do if b.Parent then paintToggle(b, __TH.Player.repeatPlaylist) end end
end
__TH.UpdateCompactPlayer = syncPlayerUI
layoutCompactPlayer()
__TH.Player.listeners[#__TH.Player.listeners + 1] = syncPlayerUI

-- view switching
function showView(name, force)
	if name == "home" then refreshHome() end
	if name == "global" and (force or currentView ~= "global") then loadGlobal() end
	currentView = name
	for k, v in pairs(views) do v.Visible = (k == name) end
	for _, button in ipairs({ homeBtn, globeBtn, spotifyHeaderBtn }) do
		local active = (button == homeBtn and name == "home") or (button == globeBtn and name == "global") or (button == spotifyHeaderBtn and name == "spotify")
		button.BackgroundColor3 = active and Color3.fromRGB(226, 255, 242) or (button == spotifyHeaderBtn and Color3.fromRGB(27, 101, 68) or __TH.C.row)
		for _, c in ipairs(button:GetChildren()) do if c:IsA("ImageLabel") then c.ImageColor3 = active and Color3.fromRGB(7, 32, 22) or __TH.C.text end end
	end
end

-- open / close / toggle + progress loop
local musicOpen = false
function __TH.MusicUI.Open()
	if musicOpen then return end
	musicOpen = true
	mwin.Visible = true
	musicScale.Scale = 0.94
	__TH.tw(musicScale, 0.24, { Scale = 1 }, Enum.EasingStyle.Back)
	showView(currentView)
	__TH.Stars.start(starLayer)
	syncPlayerUI()
end
function __TH.MusicUI.Close()
	if not musicOpen then return end
	musicOpen = false
	__TH.Stars.stop()
	if fullOpen then setFull(false) end
	local t = __TH.tw(musicScale, 0.16, { Scale = 0.94 }, Enum.EasingStyle.Quint)
	t.Completed:Once(function()
		if not musicOpen then
			mwin.Visible = false; musicScale.Scale = 1
			syncPlayerUI()
		end
	end)
end
function __TH.MusicUI.Toggle() if musicOpen then __TH.MusicUI.Close() else __TH.MusicUI.Open() end end

local pAcc, fAcc, fCount = 0, 0, 0
__TH.track(__TH.RunService.Heartbeat:Connect(function(dt)
	fAcc = fAcc + dt; fCount = fCount + 1; pAcc = pAcc + dt
	if fAcc >= 0.5 then
		local rate = math.round(fCount / fAcc); fAcc, fCount = 0, 0
		if hubVisible and not collapsed then
			local col = rate >= 55 and __TH.C.green or (rate >= 30 and __TH.C.yellow or __TH.C.red)
			fpsLbl.Text, fpsLbl.TextColor3, fpsIcon.ImageColor3 = rate .. " FPS", col, col
			local okp, ms = pcall(function() return math.round(__TH.LP:GetNetworkPing() * 1000) end)
			if okp then
				local pc = ms < 80 and __TH.C.green or (ms < 150 and __TH.C.yellow or __TH.C.red)
				pingLbl.Text, pingLbl.TextColor3, pingIcon.ImageColor3 = "Ping " .. ms .. " ms", pc, pc
			end
		end
	end
	if pAcc >= 0.15 and __TH.Player.current then
		pAcc = 0
		local len, pos = __TH.sound.TimeLength, __TH.sound.TimePosition
		local r = len > 0 and math.clamp(pos / len, 0, 1) or 0
		miniFill.Size = UDim2.fromScale(r, 1)
		__TH.CompactPlayer.progressFill.Size = UDim2.fromScale(r, 1)
		__TH.CompactPlayer.timeCurrent.Text = __TH.formatTime(pos)
		__TH.CompactPlayer.timeTotal.Text = __TH.formatTime(len)
		if fullOpen and musicOpen then
			tCur.Text, tEnd.Text = __TH.formatTime(pos), __TH.formatTime(len)
			if not scrubbing then fullFill.Size = UDim2.fromScale(r, 1); fullKnob.Position = UDim2.fromScale(r, 0.5) end
		end
	end
end))

--========================== 14. FLOATING PLAYER BUTTON (bottom-right, bobbing) ==========================
local floatBtn = __TH.new("ImageButton", { AutoButtonColor = false, BackgroundColor3 = __TH.C.crimson, AnchorPoint = Vector2.new(1, 1),
	Position = UDim2.new(1, -18, 1, -14), Size = UDim2.fromOffset(52, 52), ZIndex = 22, Image = "" }, __TH.root)
__TH.corner(floatBtn, 26); __TH.stroke(floatBtn, __TH.C.gold, 2, 0.2)
__TH.ico(floatBtn, "headphones", 26, __TH.CENTER, __TH.C.text, Vector2.new(0.5, 0.5)).ZIndex = 23
floatBtn.Activated:Connect(function()
	if __TH.Player.current then
		if __TH.CompactPlayer.card.Visible then
			__TH.CompactPlayer.manualState = "hidden"
		else
			__TH.CompactPlayer.manualState = "shown"
		end
		if __TH.UpdateCompactPlayer then __TH.UpdateCompactPlayer() end
	else
		__TH.MusicUI.Toggle()
	end
end)
__TH.floatBtn = floatBtn
local bob = __TH.track(__TH.TweenService:Create(floatBtn, TweenInfo.new(1.3, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Position = UDim2.new(1, -18, 1, -34) }))
bob:Play()
syncPlayerUI()

--========================== 15. PUBLIC API ==========================
local MusicAPI = {}
function MusicAPI:SetVolume(v) local ok = __TH.Player.setVolume(v); if ok then __TH.emit() end return ok end
function MusicAPI:GetVolume() return __TH.Player.getVolume() end
function MusicAPI:AddSong(args) local s, e = __TH.Lib.addSong(args); if s then refreshHome() end return s, e end
function MusicAPI:CreatePlaylist(args) local p, e = __TH.Lib.createPlaylist(args); if p then refreshHome() end return p, e end
function MusicAPI:AddExistingSong(song, playlistId) return __TH.Lib.addExisting(song, playlistId) end -- rejects other creators' songs
function MusicAPI:Play(song) if type(song) == "table" then __TH.Player.setQueue({ song }, 1, nil) end end
function MusicAPI:Open() __TH.MusicUI.Open() end
function MusicAPI:Close() __TH.MusicUI.Close() end
function MusicAPI:Toggle() __TH.MusicUI.Toggle() end
__TH.Hub.Music = MusicAPI
__TH.Hub.Spotify = SpotifyAPI
__TH.Hub.Notify = function(_, t, b) __TH.notify(t, b) end

local mainTab = __TH.Hub:AddTab("Main", "sparkles")
local socialTab = __TH.Hub:AddTab("Social", "link-2")
function __TH.Hub:AddButton(o) return mainTab:AddButton(o) end
function __TH.Hub:AddSocialButton(o)
	assert(type(o) == "table" and type(o.Name) == "string", "AddSocialButton needs { Name = ... }")
	o.Icon = o.Icon or "link-2"
	return socialTab:AddSocialButton(o)
end
function __TH.Hub:AddSocialPresets(links)
	local presets = {
		{ Name = "Discord", Icon = "message-circle", IconColor = Color3.fromRGB(114, 137, 255) },
		{ Name = "YouTube", Icon = "youtube", IconColor = Color3.fromRGB(255, 93, 105) },
		{ Name = "TikTok", Icon = "music-2", IconColor = Color3.fromRGB(85, 234, 225) },
	}
	for _, p in ipairs(presets) do
		local url = links and links[p.Name]
		p.SpinDuration = 0.9
		p.Callback = function()
			if not __TH.validHttps(url) then __TH.notify(p.Name, "Link not set in CONFIG.SOCIAL_LINKS") return end
			if setclipboard then pcall(setclipboard, url); __TH.notify(p.Name, "Link copied") else __TH.notify(p.Name, url, 6) end
		end
		__TH.Hub:AddSocialButton(p)
	end
end
function __TH.Hub:Destroy()
	__TH.Player.token = __TH.Player.token + 1
	__TH.RealtimeStop()
	pcall(function() __TH.sound:Stop() end)
	__TH.Stars.stop(); __TH.flushData()
	if __TH.genv.__ToxicHub == self then __TH.genv.__ToxicHub = nil end
	__TH.cleanup()
end

mainTab:AddButton({ Name = "Music Toggle", Description = "Open / close the music player", Icon = "music", Callback = function() __TH.MusicUI.Toggle() end })
mainTab:AddButton({ Name = "Mini Player Toggle", Description = "Show or hide the floating mini player", Icon = "headphones", Callback = function()
	if not __TH.Player.current then __TH.notify("Mini Player", "Play a song first."); return end
	if __TH.CompactPlayer.card.Visible then __TH.CompactPlayer.manualState = "hidden"
	else __TH.CompactPlayer.manualState = "shown" end
	if __TH.UpdateCompactPlayer then __TH.UpdateCompactPlayer() end
end })
mainTab:AddButton({ Name = "Reset window", Description = "Back to default size and position", Icon = "settings", Callback = function()
	__TH.win.AnchorPoint = Vector2.new(0.5, 0.5); __TH.win.Position = UDim2.fromScale(0.5, 0.5)
	__TH.win.Size = __TH.isMobile and UDim2.fromScale(0.94, 0.86) or UDim2.fromScale(0.58, 0.68)
	responsiveHub()
end })
mainTab:AddButton({ Name = "Destroy hub", Description = "Stop music, delete cached images, disconnect everything", Icon = "x", Callback = function() __TH.Hub:Destroy() end })
__TH.Hub:AddSocialPresets(__TH.CONFIG.SOCIAL_LINKS)

__TH.genv.__ToxicHub = __TH.Hub
__TH.loadData(); __TH.Player.setVolume(__TH.Player.getVolume()); __TH.emit(); __TH.Lib.cleanupEmptyPublic(); loadSpotifySession(); __TH.wipeMedia(); __TH.initImageCache(); __TH.Lib.allSong(); refreshHome(); showView("home")
task.spawn(__TH.Lib.syncDirty)
task.spawn(__TH.RealtimeStart)
if not __TH.CAP.request then __TH.notify("Executor", "request/http_request missing: Supabase + URL songs disabled", 6) end
if not __TH.CAP.write then __TH.notify("Executor", "writefile family missing: no local cache", 6) end
if __TH.CAP.write and not __TH.CAP.delete then __TH.notify("Executor", "listfiles/delfile missing: cached images are NOT auto-deleted", 6) end
if not __TH.SBEnabled() then __TH.notify("Supabase", "not configured - running local-only", 5) end

--========================== 16. USAGE EXAMPLES ==========================
-- Spotify Connect (requires the Supabase Edge Function bundle + Spotify app credentials):
-- local ok, info = Hub.Spotify:Connect() -- copies the OAuth sign-in URL to clipboard
-- local ok, status = Hub.Spotify:Status()
-- Hub.Spotify:Play("https://open.spotify.com/track/<TRACK_ID>")
-- Hub.Spotify:Pause(); Hub.Spotify:Next(); Hub.Spotify:Previous(); Hub.Spotify:Disconnect()
-- Social buttons (Icon = icon name | rbxassetid | Decal ID | https image url; resolved + cached automatically):
-- Hub:AddSocialButton({ Name = "My Site", Icon = "link-2", SpinDuration = 1.1, Callback = function() Hub:Notify("My Site", "clicked") end })
-- Hub:AddSocialButton({ Name = "Custom decal", Icon = "<DECAL_ID>", Callback = function() end })
--
-- Add + play a song (fill real values first; none are provided here on purpose):
-- local song = Hub.Music:AddSong({ title = "My song", sourceType = "id", source = "<MUSIC_ASSET_ID>", cover = "<DECAL_OR_IMAGE_ID_OR_HTTPS_URL>" })
-- if song then Hub.Music:Play(song); Hub.Music:Open() end
-- Hub.Music:AddSong({ title = "From URL", sourceType = "url", source = "https://<host>/<file>.mp3" })
-- Playlists:  Hub.Music:CreatePlaylist({ name = "Night drive", cover = "<ID_OR_HTTPS_URL>" })
-- Others' songs are rejected:  Hub.Music:AddExistingSong(someoneElsesSong, myPlaylistId) --> false, "cannot add another creator's song ..."

return __TH.Hub
