--[[
	Toxic Hub | Luau | Roblox executor (client side) | single file, loadstring-ready (returns Hub)
	Animated dark-neon responsive GUI + Social API + Music + Spotify Connect + Supabase REST
	Needs (feature-detected): request/http_request, writefile/readfile/isfile/makefolder, getcustomasset,
	                          listfiles/delfile (for image auto-delete)
	Override CONFIG from outside:  getgenv().ToxicHubConfig = { SUPABASE_URL = "...", ... }  before loadstring
	UNSET on purpose: SOCIAL_LINKS
]]

--========================== 0. CONFIG ==========================
local CONFIG = {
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
	SPOTIFY_BRIDGE_URL = "https://ysliushmitzoyahakeow.supabase.co/functions/v1/spotify-bridge", -- deployed Supabase Spotify bridge
}

--========================== 1. SERVICES / RE-RUN GUARD ==========================
local Players            = game:GetService("Players")
local RunService         = game:GetService("RunService")
local TweenService       = game:GetService("TweenService")
local UIS                = game:GetService("UserInputService")
local HttpService        = game:GetService("HttpService")
local SoundService       = game:GetService("SoundService")
local MarketplaceService = game:GetService("MarketplaceService")

local genv = (getgenv and getgenv()) or _G
if genv.__ToxicHub then pcall(function() genv.__ToxicHub:Destroy() end) end

if typeof(genv.ToxicHubConfig) == "table" then
	for k, v in pairs(genv.ToxicHubConfig) do
		if CONFIG[k] ~= nil and typeof(v) == typeof(CONFIG[k]) then CONFIG[k] = v end
	end
end

local LP = Players.LocalPlayer
local USER_ID = CONFIG.USER_ID ~= "" and CONFIG.USER_ID or tostring(LP.UserId)
local CREATOR = CONFIG.CREATOR_NAME ~= "" and CONFIG.CREATOR_NAME or LP.DisplayName
local isMobile = UIS.TouchEnabled and not UIS.KeyboardEnabled

--========================== 2. EXECUTOR CAPABILITIES ==========================
local httpRequest = (syn and syn.request) or (http and http.request) or http_request or request or (fluxus and fluxus.request)
local getAsset = getcustomasset or getsynasset
local CAP = {
	request = httpRequest ~= nil,
	write   = not not (writefile and readfile and isfile and makefolder),
	asset   = getAsset ~= nil,
	delete  = not not (listfiles and delfile),
}

--========================== 3. HELPERS ==========================
local Janitor = {}
local function track(x) Janitor[#Janitor + 1] = x return x end
local function cleanup()
	for i = #Janitor, 1, -1 do
		local x = Janitor[i]; Janitor[i] = nil
		local t = typeof(x)
		if t == "RBXScriptConnection" then pcall(function() x:Disconnect() end)
		elseif t == "Instance" then pcall(function() x:Destroy() end)
		elseif t == "function" then pcall(x) end
	end
end

local function new(class, props, parent)
	local o = Instance.new(class)
	if props then for k, v in pairs(props) do o[k] = v end end
	if parent then o.Parent = parent end
	return o
end
local function tw(o, t, p, style, dir)
	local tween = TweenService:Create(o, TweenInfo.new(t, style or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out), p)
	tween:Play()
	return tween
end
local function warnf(...) warn("[ToxicHub]", ...) end

-- pure helpers (checkable without the game)
local function urlEncode(s)
	return (tostring(s):gsub("[^%w%-_%.~]", function(c) return string.format("%%%02X", string.byte(c)) end))
end
local function djb2(s)
	local h = 5381
	for i = 1, #s do h = (h * 33 + string.byte(s, i)) % 4294967296 end
	return string.format("%08x", h)
end
local function formatTime(sec)
	sec = math.max(0, math.floor(sec or 0))
	return string.format("%d:%02d", sec // 60, sec % 60)
end
local function isUuid(s) return type(s) == "string" and #s >= 32 and #s <= 40 and s:match("^[%x%-]+$") ~= nil end
local function guid() return HttpService:GenerateGUID(false):lower() end
local function validHttps(u) return type(u) == "string" and u:match("^https://[^%s/]+[^%s]*$") ~= nil end
local function normalizeCover(input)
	input = tostring(input or ""):gsub("^%s+", ""):gsub("%s+$", "")
	if input == "" then return "" end
	if #input > 1000 then return nil, "cover link too long" end
	if input:match("^https://[^%s/]+[^%s]*$") then return input end
	if input:match("^rbxassetid://%d+$") or input:match("^%d+$") then return input end
	return nil, "cover must be an https link or a Roblox image/decal id"
end
local function songWeight(isOwn, ownCount, extCount)
	if isOwn then return ownCount > 0 and CONFIG.OWN_WEIGHT / ownCount or 0 end
	return extCount > 0 and CONFIG.EXTERNAL_WEIGHT / extCount or 0
end
local function pickWeighted(items, weightOf, rand)
	local total, ws = 0, {}
	for i, it in ipairs(items) do local w = math.max(0, weightOf(it)); ws[i] = w; total += w end
	if total <= 0 then return nil end
	local r = rand() * total
	for i, w in ipairs(ws) do r -= w; if r < 0 then return items[i] end end
	return items[#items]
end

--========================== 4. ICONS / THEME ==========================
-- ids copied from the Xexro bundle you provided
local Icons = {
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
local C = {
	bg = Color3.fromRGB(8, 11, 19), panel = Color3.fromRGB(15, 21, 34), row = Color3.fromRGB(23, 32, 49),
	rowHover = Color3.fromRGB(37, 51, 76), crimson = Color3.fromRGB(120, 104, 255), crimsonDim = Color3.fromRGB(57, 54, 130),
	gold = Color3.fromRGB(91, 235, 218), text = Color3.fromRGB(239, 245, 255), sub = Color3.fromRGB(137, 153, 177),
	green = Color3.fromRGB(78, 235, 167), yellow = Color3.fromRGB(255, 207, 112), red = Color3.fromRGB(255, 103, 132),
}

local function corner(o, r) return new("UICorner", { CornerRadius = UDim.new(0, r or 8) }, o) end
local function stroke(o, color, th, tr)
	return new("UIStroke", { Color = color, Thickness = th or 1, Transparency = tr or 0, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, o)
end
local function pad(o, l, t, r, b)
	return new("UIPadding", { PaddingLeft = UDim.new(0, l), PaddingTop = UDim.new(0, t or l), PaddingRight = UDim.new(0, r or l), PaddingBottom = UDim.new(0, b or t or l) }, o)
end
local function listLayout(o, gap, dir, ha)
	return new("UIListLayout", { Padding = UDim.new(0, gap or 6), SortOrder = Enum.SortOrder.LayoutOrder,
		FillDirection = dir or Enum.FillDirection.Vertical, HorizontalAlignment = ha or Enum.HorizontalAlignment.Left }, o)
end
local function label(parent, o)
	return new("TextLabel", {
		BackgroundTransparency = 1, Text = o.Text or "", TextSize = o.Size or 13,
		Font = o.Bold and Enum.Font.GothamBold or Enum.Font.Gotham, TextColor3 = o.Color or C.text,
		TextXAlignment = o.AlignX or Enum.TextXAlignment.Left, TextYAlignment = o.AlignY or Enum.TextYAlignment.Center,
		TextTruncate = o.Wrap and Enum.TextTruncate.None or Enum.TextTruncate.AtEnd, TextWrapped = o.Wrap or false,
		Position = o.Pos or UDim2.new(), Size = o.Dim or UDim2.new(1, 0, 0, 18), AnchorPoint = o.Anchor or Vector2.zero,
		AutomaticSize = o.Auto or Enum.AutomaticSize.None, ZIndex = o.Z or 1, LayoutOrder = o.Order or 0,
	}, parent)
end
local function ico(parent, name, size, pos, color, anchor)
	return new("ImageLabel", { BackgroundTransparency = 1, Image = Icons[name] or "", ImageColor3 = color or C.text,
		Size = UDim2.fromOffset(size, size), Position = pos or UDim2.new(), AnchorPoint = anchor or Vector2.zero }, parent)
end
local CENTER = UDim2.fromScale(0.5, 0.5)
local function btn(parent, o)
	local base, hov = o.Color or C.row, o.Hover or C.rowHover
	local b = new("TextButton", {
		AutoButtonColor = false, Text = o.Text or "", Font = Enum.Font.GothamMedium, TextSize = o.TextSize or 13,
		TextColor3 = o.TextColor or C.text, BackgroundColor3 = base, BackgroundTransparency = o.Transparency or 0,
		Size = o.Size or UDim2.fromOffset(100, 32), Position = o.Position or UDim2.new(), AnchorPoint = o.Anchor or Vector2.zero,
		LayoutOrder = o.Order or 0, ZIndex = o.Z or 1,
	}, parent)
	corner(b, o.Radius or 8)
	if o.Stroke then stroke(b, o.Stroke, 1, 0.55) end
	local motion = new("UIScale", { Scale = 1 }, b)
	b.MouseEnter:Connect(function()
		tw(b, 0.14, { BackgroundColor3 = hov })
		if not UIS.TouchEnabled then tw(motion, 0.14, { Scale = 1.025 }, Enum.EasingStyle.Quint) end
	end)
	b.MouseLeave:Connect(function()
		tw(b, 0.14, { BackgroundColor3 = base })
		tw(motion, 0.14, { Scale = 1 }, Enum.EasingStyle.Quint)
	end)
	if o.Callback then
		b.Activated:Connect(function()
			tw(motion, 0.07, { Scale = 0.965 }, Enum.EasingStyle.Quad)
			task.delay(0.075, function() if motion.Parent then tw(motion, 0.16, { Scale = 1 }, Enum.EasingStyle.Back) end end)
			local ok, e = pcall(o.Callback, b); if not ok then warnf(e) end
		end)
	end
	return b
end
local function iconBtn(parent, iconName, size, pos, cb, o)
	o = o or {}
	local b = btn(parent, { Size = UDim2.fromOffset(size, size), Position = pos, Callback = cb, Radius = o.Radius or size // 2,
		Color = o.Color or C.row, Hover = o.Hover, Transparency = o.Transparency, Anchor = o.Anchor, Z = o.Z, Order = o.Order })
	local i = ico(b, iconName, math.floor(size * (o.Scale or 0.5)), CENTER, o.IconColor or C.text, Vector2.new(0.5, 0.5))
	return b, i
end

--========================== 5. LOCAL STORE (JSON cache) ==========================
local ROOT_DIR, CACHE_DIR = CONFIG.FOLDER, CONFIG.FOLDER .. "/cache"
local IMG_DIR, AUD_DIR = CACHE_DIR .. "/img", CACHE_DIR .. "/audio"
local DATA_FILE = ROOT_DIR .. "/data.json"
local data = { version = 1, playlists = {}, songs = {}, likes = {}, assets = {} }

local function mkdir(p)
	if not CAP.write then return end
	pcall(function() if not (isfolder and isfolder(p)) then makefolder(p) end end)
end
local function loadData()
	if not CAP.write then return end
	mkdir(ROOT_DIR); mkdir(CACHE_DIR); mkdir(IMG_DIR); mkdir(AUD_DIR)
	if isfile(DATA_FILE) then
		local ok, dec = pcall(function() return HttpService:JSONDecode(readfile(DATA_FILE)) end)
		if ok and type(dec) == "table" and dec.version == 1 then
			for k in pairs(data) do if type(dec[k]) == "table" then data[k] = dec[k] end end
		end
	end
end
local saveToken = 0
local function flushData()
	if not CAP.write then return end
	pcall(function() writefile(DATA_FILE, HttpService:JSONEncode(data)) end)
end
local function saveData()
	if not CAP.write then return end
	saveToken += 1
	local t = saveToken
	task.delay(0.4, function() if t == saveToken then flushData() end end)
end

--========================== 6. ASSET RESOLVER (decal id / url / rbxassetid) ==========================
local AUDIO_EXT = { mp3 = true, ogg = true }
local IMAGE_EXT = { png = true, jpg = true, jpeg = true, bmp = true, tga = true }

-- audio: downloaded once into cache/audio (kept)
local function downloadCached(url)
	if not (CAP.request and CAP.write and CAP.asset) then
		return nil, "executor lacks request / writefile / getcustomasset"
	end
	local ext = (url:match("%.(%a%w%w%w?)[%?#]") or url:match("%.(%a%w%w%w?)$") or ""):lower()
	if not AUDIO_EXT[ext] then ext = "mp3" end
	local path = string.format("%s/%s.%s", AUD_DIR, djb2(url), ext)
	if not isfile(path) then
		local ok, res = pcall(httpRequest, { Url = url, Method = "GET" })
		if not ok or type(res) ~= "table" then return nil, "request failed" end
		local good = res.Success
		if good == nil then good = (res.StatusCode or 0) >= 200 and (res.StatusCode or 0) < 300 end
		if not good or type(res.Body) ~= "string" or #res.Body == 0 then return nil, "download failed (" .. tostring(res.StatusCode) .. ")" end
		if #res.Body > 40 * 1024 * 1024 then return nil, "file too large" end
		if not pcall(writefile, path, res.Body) then return nil, "writefile failed" end
	end
	local ok, asset = pcall(getAsset, path)
	if ok and asset then return asset end
	return nil, "getcustomasset failed"
end

local function decalToImage(id)
	local key = "d" .. id
	if data.assets[key] then return data.assets[key] end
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
	data.assets[key] = out; saveData()
	return out
end

-- images: local file, deleted after IMG_TTL seconds without use, wiped on every run / destroy
local IMG_TTL = 60
local imgByUrl, inflight, imageMemo = {}, {}, {}  -- url -> {path,last} | url -> true | input -> asset

local function sniffImageExt(b)
	if b:sub(1, 8) == "\137PNG\r\n\26\n" then return "png" end
	if b:sub(1, 3) == "\255\216\255" then return "jpg" end
	if b:sub(1, 2) == "BM" then return "bmp" end
end
local function cachedImageAsset(url)
	local rec = imgByUrl[url]
	if rec and isfile(rec.path) then
		local ok, asset = pcall(getAsset, rec.path)
		if ok and asset then rec.last = os.clock(); return asset end
	end
end
local function downloadImage(url)
	local ok, res = pcall(httpRequest, { Url = url, Method = "GET" })
	if not ok or type(res) ~= "table" then return nil, "request failed" end
	local good = res.Success
	if good == nil then good = (res.StatusCode or 0) >= 200 and (res.StatusCode or 0) < 300 end
	local b = res.Body
	if not good or type(b) ~= "string" or #b == 0 then return nil, "download failed (" .. tostring(res.StatusCode) .. ")" end
	if #b > 8 * 1024 * 1024 then return nil, "image too large" end
	local ext = sniffImageExt(b)
	if not ext then return nil, "not a png/jpg/bmp image" end
	local path = string.format("%s/%s.%s", IMG_DIR, djb2(url), ext)
	if not pcall(writefile, path, b) then return nil, "writefile failed" end
	imgByUrl[url] = { path = path, last = os.clock() }
	local okA, asset = pcall(getAsset, path)
	if okA and asset then return asset end
	return nil, "getcustomasset failed"
end
local function imageFromUrl(url)
	if not (CAP.request and CAP.write and CAP.asset) then return nil, "executor lacks request / writefile / getcustomasset" end
	local hit = cachedImageAsset(url)
	if hit then return hit end
	local t0 = os.clock()
	while inflight[url] and os.clock() - t0 < 15 do task.wait(0.05) end -- one download per url
	hit = cachedImageAsset(url)
	if hit then return hit end
	inflight[url] = true
	local ok, a, b = pcall(downloadImage, url)
	inflight[url] = nil
	if not ok then return nil, tostring(a) end
	return a, b
end

local function wipeDir(dir)
	if not (CAP.write and CAP.delete) then return end
	local ok, files = pcall(listfiles, dir)
	if not ok or type(files) ~= "table" then return end
	for _, f in ipairs(files) do pcall(delfile, f) end
end
local function sweepImages()
	local now = os.clock()
	for url, rec in pairs(imgByUrl) do
		if now - rec.last > IMG_TTL and not inflight[url] then
			imgByUrl[url] = nil
			imageMemo[url] = nil
			pcall(delfile, rec.path)
		end
	end
end
local function initImageCache()
	wipeDir(IMG_DIR) -- fresh run: delete every cached image
	if CAP.write and CAP.delete then -- legacy images from the old flat cache folder
		local ok, files = pcall(listfiles, CACHE_DIR)
		if ok and type(files) == "table" then
			for _, f in ipairs(files) do
				local ext = tostring(f):match("%.(%a+)$")
				if ext and IMAGE_EXT[ext:lower()] then pcall(delfile, f) end
			end
		end
	end
	local alive = true
	track(function() alive = false; wipeDir(IMG_DIR) end) -- destroy: stop sweeper + delete images
	task.spawn(function()
		while alive do
			task.wait(10)
			if alive then pcall(sweepImages) end
		end
	end)
end

local function resolveImage(input)
	if input == nil or input == "" then return nil end
	input = tostring(input)
	if imageMemo[input] then
		local rec = imgByUrl[input]
		if rec then rec.last = os.clock() end -- memo hit counts as "used"
		return imageMemo[input]
	end
	local out
	if input:match("^rbxasset://") then out = input
	else
		local id = input:match("^rbxassetid://(%d+)$") or input:match("^(%d+)$")
			or input:match("roblox%.com/.-[?&]id=(%d+)") or input:match("create%.roblox%.com/store/asset/(%d+)")
		if id then out = decalToImage(id)
		elseif validHttps(input) then out = (imageFromUrl(input)) end
	end
	if out then imageMemo[input] = out end -- failures are NOT memoized, so they retry
	return out
end
local function setImage(img, input)
	img:SetAttribute("src", tostring(input or ""))
	img.Image = ""
	if not input or input == "" then return end
	task.spawn(function()
		local r = resolveImage(input)
		if r and img.Parent and img:GetAttribute("src") == tostring(input) then img.Image = r end
	end)
end
local function resolveAudio(song)
	if song.source_type == "id" then
		local id = tostring(song.source):match("(%d+)")
		if not id then return nil, "bad music id" end
		return "rbxassetid://" .. id
	end
	return downloadCached(tostring(song.source))
end

--========================== 7. SUPABASE REST CLIENT ==========================
local SB = {}
function SB.enabled()
	return CAP.request and CONFIG.SUPABASE_URL:match("^https://") ~= nil and CONFIG.SUPABASE_ANON_KEY ~= ""
end
local function supabaseBase()
	local u = CONFIG.SUPABASE_URL:gsub("/+$", "")
	u = u:gsub("/rest/v1$", "")
	return u
end
function SB.call(method, path, body, prefer)
	if not SB.enabled() then return false, "Supabase not configured" end
	local headers = {
		["apikey"] = CONFIG.SUPABASE_ANON_KEY, ["Content-Type"] = "application/json",
		["Prefer"] = prefer or "return=representation", ["x-user-id"] = USER_ID, -- read by the RLS helper in the SQL file
	}
	if not CONFIG.SUPABASE_ANON_KEY:match("^sb_") then -- legacy JWT keys also go in Authorization
		headers["Authorization"] = "Bearer " .. CONFIG.SUPABASE_ANON_KEY
	end
	local ok, res = pcall(httpRequest, {
		Url = supabaseBase() .. "/rest/v1/" .. path, Method = method, Headers = headers,
		Body = body ~= nil and HttpService:JSONEncode(body) or nil,
	})
	if not ok or type(res) ~= "table" then return false, tostring(res) end
	local good = res.Success
	if good == nil then good = (res.StatusCode or 0) >= 200 and (res.StatusCode or 0) < 300 end
	if not good then return false, tostring(res.StatusCode) .. " " .. tostring(res.Body):sub(1, 160) end
	if type(res.Body) ~= "string" or res.Body == "" then return true, nil end
	local dok, dec = pcall(function() return HttpService:JSONDecode(res.Body) end)
	return true, dok and dec or nil
end

local function remotePlaylist(p)
	return { id = p.id, owner_id = p.owner_id, creator_name = p.creator_name, name = p.name, cover = p.cover or "", is_public = p.is_public }
end
local function remoteSong(s)
	return { id = s.id, playlist_id = s.playlist_id, owner_id = s.owner_id, creator_name = s.creator_name, title = s.title,
		source_type = s.source_type, source = s.source, cover = s.cover or "", is_public = s.is_public, position = s.position or 0 }
end
local function cleanTerm(t) return urlEncode((tostring(t):gsub("[%*%(%),\"\\%%_]", ""):sub(1, 40))) end

local Global = {}
local ME = urlEncode(USER_ID)
function Global.publicPlaylists() return SB.call("GET", "playlists?is_public=eq.true&order=created_at.desc&limit=40") end
function Global.search(term)
	local t = cleanTerm(term)
	if t == "" then return Global.publicPlaylists() end
	return SB.call("GET", string.format("playlists?is_public=eq.true&or=(name.ilike.*%s*,creator_name.ilike.*%s*)&order=created_at.desc&limit=40", t, t))
end
function Global.songs(playlistId)
	if not isUuid(playlistId) then return false, "bad id" end
	return SB.call("GET", "songs?playlist_id=eq." .. playlistId .. "&is_public=eq.true&order=position.asc,created_at.asc")
end
function Global.autoplayPool() return SB.call("GET", "songs?is_public=eq.true&order=created_at.desc&limit=50") end
function Global.pushPlaylist(pl, songs)
	local ok, err = SB.call("POST", "playlists?on_conflict=id", { remotePlaylist(pl) }, "resolution=merge-duplicates,return=minimal")
	if not ok then return false, err end
	if #songs > 0 then
		local rows = {}
		for i, s in ipairs(songs) do rows[i] = remoteSong(s) end
		return SB.call("POST", "songs?on_conflict=id", rows, "resolution=merge-duplicates,return=minimal")
	end
	return true
end
function Global.pushSong(s)
	return SB.call("POST", "songs?on_conflict=id", { remoteSong(s) }, "resolution=merge-duplicates,return=minimal")
end
function Global.unpublish(plId)
	if not isUuid(plId) then return false, "bad id" end
	local ok, err = SB.call("PATCH", string.format("playlists?id=eq.%s&owner_id=eq.%s", plId, ME), { is_public = false }, "return=minimal")
	if not ok then return false, err end
	return SB.call("PATCH", string.format("songs?playlist_id=eq.%s&owner_id=eq.%s", plId, ME), { is_public = false }, "return=minimal")
end
function Global.deleteSong(id)
	if not isUuid(id) then return false end
	return SB.call("DELETE", string.format("songs?id=eq.%s&owner_id=eq.%s", id, ME), nil, "return=minimal")
end
function Global.deletePlaylist(id)
	if not isUuid(id) then return false end
	return SB.call("DELETE", string.format("playlists?id=eq.%s&owner_id=eq.%s", id, ME), nil, "return=minimal")
end
function Global.likes() return SB.call("GET", string.format("playlist_likes?user_id=eq.%s&select=playlist_id,playlists(*)&order=created_at.desc", ME)) end
function Global.like(plId)
	return SB.call("POST", "playlist_likes?on_conflict=user_id,playlist_id", { user_id = USER_ID, playlist_id = plId }, "resolution=ignore-duplicates,return=minimal")
end
function Global.unlike(plId)
	if not isUuid(plId) then return false end
	return SB.call("DELETE", string.format("playlist_likes?user_id=eq.%s&playlist_id=eq.%s", ME, plId), nil, "return=minimal")
end

--========================== 8. LIBRARY (my playlists / songs / likes) ==========================
local Lib = {}
function Lib.allSong()
	for _, p in ipairs(data.playlists) do if p.system and p.owner_id == USER_ID then return p end end
	local p = { id = guid(), owner_id = USER_ID, creator_name = CREATOR, name = "All song", cover = "", is_public = false, system = true }
	table.insert(data.playlists, p); saveData()
	return p
end
function Lib.myPlaylists()
	Lib.allSong()
	local out = {}
	for _, p in ipairs(data.playlists) do if p.owner_id == USER_ID then out[#out + 1] = p end end
	table.sort(out, function(a, b)
		if (a.system or false) ~= (b.system or false) then return a.system == true end
		return (a.ts or 0) < (b.ts or 0)
	end)
	return out
end
function Lib.findPlaylist(id) for _, p in ipairs(data.playlists) do if p.id == id then return p end end end
function Lib.songsOf(plId)
	local out = {}
	for _, s in ipairs(data.songs) do if s.playlist_id == plId and s.owner_id == USER_ID then out[#out + 1] = s end end
	table.sort(out, function(a, b) if (a.position or 0) ~= (b.position or 0) then return (a.position or 0) < (b.position or 0) end return (a.ts or 0) < (b.ts or 0) end)
	return out
end
function Lib.allMySongs()
	local out = {}
	for _, s in ipairs(data.songs) do if s.owner_id == USER_ID then out[#out + 1] = s end end
	return out
end
function Lib.createPlaylist(args)
	local name = tostring(args.name or ""):gsub("^%s+", ""):gsub("%s+$", "")
	if name == "" or #name > 80 then return nil, "name must be 1-80 chars" end
	local cover, cerr = normalizeCover(args.cover)
	if not cover then return nil, cerr end
	local p = { id = guid(), owner_id = USER_ID, creator_name = CREATOR, name = name, cover = cover, is_public = false, ts = os.time() }
	table.insert(data.playlists, p); saveData()
	return p
end
-- RULE: only my own songs may live in my own playlists
function Lib.addExisting(song, plId)
	local pl = Lib.findPlaylist(plId)
	if not pl or pl.owner_id ~= USER_ID then return false, "unknown playlist" end
	if type(song) ~= "table" or song.owner_id ~= USER_ID then return false, "cannot add another creator's song to your playlist" end
	song.playlist_id = plId; song.is_public = pl.is_public
	song.position = #Lib.songsOf(plId) + 1
	saveData()
	return true
end
function Lib.addSong(args)
	local pl = args.playlistId and Lib.findPlaylist(args.playlistId) or Lib.allSong()
	if not pl or pl.owner_id ~= USER_ID then return nil, "unknown playlist" end
	local title = tostring(args.title or ""):gsub("^%s+", ""):gsub("%s+$", "")
	if title == "" or #title > 120 then return nil, "title must be 1-120 chars" end
	local cover, cerr = normalizeCover(args.cover)
	if not cover then return nil, cerr end
	local st, src = args.sourceType, tostring(args.source or "")
	if st == "id" then
		src = src:match("^rbxassetid://(%d+)$") or src:match("^(%d+)$")
		if not src then return nil, "music id must be numeric" end
	elseif st == "url" then
		if not validHttps(src) then return nil, "url must be https" end
		if not (CAP.request and CAP.write and CAP.asset) then return nil, "executor lacks request/writefile/getcustomasset" end
	else return nil, "bad source type" end
	local s = { id = guid(), playlist_id = pl.id, owner_id = USER_ID, creator_name = CREATOR, title = title, source_type = st, source = src,
		cover = cover, is_public = pl.is_public, position = #Lib.songsOf(pl.id) + 1, ts = os.time() }
	table.insert(data.songs, s); saveData()
	if pl.is_public then task.spawn(function() local ok, e = Global.pushSong(s); if not ok then pl.dirty = true; saveData(); warnf("song sync:", e) end end) end
	return s
end
function Lib.setPublic(pl, value)
	pl.is_public = value
	local songs = Lib.songsOf(pl.id)
	for _, s in ipairs(songs) do s.is_public = value end
	saveData()
	if not SB.enabled() then pl.dirty = true; saveData(); return false, "Supabase not configured - saved locally" end
	local ok, err
	if value then ok, err = Global.pushPlaylist(pl, songs) else ok, err = Global.unpublish(pl.id) end
	pl.dirty = not ok; saveData()
	return ok, err
end
function Lib.syncDirty()
	if not SB.enabled() then return end
	for _, p in ipairs(Lib.myPlaylists()) do
		if p.dirty then
			local ok
			if p.is_public then ok = Global.pushPlaylist(p, Lib.songsOf(p.id)) else ok = Global.unpublish(p.id) end
			if ok then p.dirty = false end
		end
	end
	saveData()
end
function Lib.deleteSong(id)
	for i, s in ipairs(data.songs) do
		if s.id == id and s.owner_id == USER_ID then
			table.remove(data.songs, i); saveData()
			if s.is_public and SB.enabled() then task.spawn(Global.deleteSong, id) end
			return true
		end
	end
	return false
end
function Lib.deletePlaylist(id)
	local pl = Lib.findPlaylist(id)
	if not pl or pl.system or pl.owner_id ~= USER_ID then return false end
	for i = #data.songs, 1, -1 do if data.songs[i].playlist_id == id then table.remove(data.songs, i) end end
	for i, p in ipairs(data.playlists) do if p.id == id then table.remove(data.playlists, i) break end end
	saveData()
	if SB.enabled() then task.spawn(Global.deletePlaylist, id) end
	return true
end
function Lib.isLiked(id) return data.likes[id] ~= nil end
function Lib.toggleLike(pl) -- yields on network; call inside task.spawn
	if pl.owner_id == USER_ID then return false end
	if data.likes[pl.id] then
		data.likes[pl.id] = nil; saveData()
		if SB.enabled() then Global.unlike(pl.id) end
	else
		data.likes[pl.id] = remotePlaylist(pl); saveData()
		if SB.enabled() then local ok, e = Global.like(pl.id); if not ok then warnf("like sync:", e) end end
	end
	return true
end
function Lib.likedList()
	local out = {}
	for _, p in pairs(data.likes) do out[#out + 1] = p end
	table.sort(out, function(a, b) return tostring(a.name) < tostring(b.name) end)
	return out
end

--========================== 9. GUI BASE ==========================
local gui = new("ScreenGui", { Name = HttpService:GenerateGUID(false), ResetOnSpawn = false, IgnoreGuiInset = true,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling, DisplayOrder = 999 })
local parentOk = pcall(function()
	if gethui then gui.Parent = gethui() else gui.Parent = game:GetService("CoreGui") end
end)
if not parentOk or not gui.Parent then gui.Parent = LP:WaitForChild("PlayerGui") end
track(gui)
local root = new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 }, gui)

local function toTopLeft(f)
	if f.AnchorPoint ~= Vector2.zero then
		local p = f.AbsolutePosition - root.AbsolutePosition
		f.AnchorPoint = Vector2.zero
		f.Position = UDim2.fromOffset(p.X, p.Y)
	end
end
local function isPointer(i) return i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch end
local function isMove(i, active)
	return i == active or (i.UserInputType == Enum.UserInputType.MouseMovement and active.UserInputType == Enum.UserInputType.MouseButton1)
end
local function makeDraggable(handle, target)
	local active, startPos, origin
	handle.InputBegan:Connect(function(i)
		if isPointer(i) then
			toTopLeft(target); active, startPos, origin = i, i.Position, target.Position
			i.Changed:Connect(function() if i.UserInputState == Enum.UserInputState.End and active == i then active = nil end end)
		end
	end)
	track(UIS.InputChanged:Connect(function(i)
		if active and isMove(i, active) then
			local d, rs, sz = i.Position - startPos, root.AbsoluteSize, target.AbsoluteSize
			target.Position = UDim2.fromOffset(math.clamp(origin.X.Offset + d.X, 0, math.max(0, rs.X - sz.X)),
				math.clamp(origin.Y.Offset + d.Y, 0, math.max(0, rs.Y - sz.Y)))
		end
	end))
end
local function makeResizable(handle, target, minV, maxV)
	local active, startPos, startSize
	handle.InputBegan:Connect(function(i)
		if isPointer(i) then
			toTopLeft(target); active, startPos, startSize = i, i.Position, target.AbsoluteSize
			i.Changed:Connect(function() if i.UserInputState == Enum.UserInputState.End and active == i then active = nil end end)
		end
	end)
	track(UIS.InputChanged:Connect(function(i)
		if active and isMove(i, active) then
			local d = i.Position - startPos
			local room = root.AbsoluteSize - (target.AbsolutePosition - root.AbsolutePosition)
			local w = math.clamp(startSize.X + d.X, minV.X, math.max(minV.X, math.min(maxV.X, room.X)))
			local h = math.clamp(startSize.Y + d.Y, minV.Y, math.max(minV.Y, math.min(maxV.Y, room.Y)))
			target.Size = UDim2.fromOffset(w, h)
		end
	end))
end
local function cornerAccents(f)
	for _, c in ipairs({ { 0, 0, 1, 1 }, { 1, 0, -1, 1 }, { 0, 1, 1, -1 }, { 1, 1, -1, -1 } }) do
		local ax, ay, dx, dy = c[1], c[2], c[3], c[4]
		for _, sz in ipairs({ Vector2.new(16, 2), Vector2.new(2, 16) }) do
			new("Frame", { BackgroundColor3 = C.gold, BorderSizePixel = 0, AnchorPoint = Vector2.new(ax, ay),
				Position = UDim2.new(ax, dx * 3, ay, dy * 3), Size = UDim2.fromOffset(sz.X, sz.Y), ZIndex = 30 }, f)
		end
	end
end
local function coverBox(parent, size, pos, anchor)
	local f = new("Frame", { BackgroundColor3 = C.crimsonDim, Size = UDim2.fromOffset(size, size), Position = pos or UDim2.new(),
		AnchorPoint = anchor or Vector2.zero, ClipsDescendants = true }, parent)
	corner(f, 6)
	ico(f, "music", math.floor(size * 0.45), CENTER, C.gold, Vector2.new(0.5, 0.5)).ImageTransparency = 0.4
	local img = new("ImageLabel", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ScaleType = Enum.ScaleType.Crop, ZIndex = 2 }, f)
	return f, img
end

-- toasts
local toasts = new("Frame", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -12, 0, 12), Size = UDim2.fromOffset(260, 0),
	AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, ZIndex = 60 }, root)
listLayout(toasts, 6, nil, Enum.HorizontalAlignment.Right)
local function notify(title, body, dur)
	local f = new("Frame", { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundColor3 = C.panel, ZIndex = 60 }, toasts)
	corner(f, 8); stroke(f, C.crimson, 1, 0.3); pad(f, 10, 8); listLayout(f, 2)
	label(f, { Text = tostring(title), Size = 13, Bold = true, Color = C.gold, Dim = UDim2.new(1, 0, 0, 16), Z = 61 })
	if body and body ~= "" then label(f, { Text = tostring(body), Size = 12, Color = C.text, Wrap = true, Dim = UDim2.new(1, 0, 0, 0), Auto = Enum.AutomaticSize.Y, Z = 61, Order = 2 }) end
	task.delay(dur or 3.5, function() if f.Parent then f:Destroy() end end)
end

--========================== 10. PLAYER ENGINE ==========================
local sound = track(new("Sound", { Name = "ToxicHubSound", Volume = 1, Looped = false }, SoundService))
local Player = { queue = {}, order = {}, pos = 0, current = nil, ctx = nil, shuffle = false, repeatOne = false, repeatPlaylist = false,
	history = {}, external = {}, externalAt = -1e9, token = 0, failures = 0, state = "stopped", listeners = {} }
local function emit() for _, f in ipairs(Player.listeners) do pcall(f) end end

function Player.refreshExternal()
	if not SB.enabled() or os.clock() - Player.externalAt < 300 then return end
	Player.externalAt = os.clock()
	task.spawn(function()
		local ok, rows = Global.autoplayPool()
		if ok and type(rows) == "table" then Player.external = rows end
	end)
end
function Player.rebuildOrder(cur)
	local n = #Player.queue
	local order = {}
	for i = 1, n do order[i] = i end
	if Player.shuffle and n > 1 then
		for i = n, 2, -1 do local j = math.random(i); order[i], order[j] = order[j], order[i] end
		for i, v in ipairs(order) do if v == cur then order[1], order[i] = order[i], order[1] break end end
	end
	Player.order, Player.pos = order, 1
	for i, v in ipairs(order) do if v == cur then Player.pos = i break end end
end
function Player.load(song, skipHistory)
	Player.token += 1
	local tok = Player.token
	if Player.current and not skipHistory then
		table.insert(Player.history, Player.current)
		if #Player.history > 50 then table.remove(Player.history, 1) end
	end
	Player.current, Player.state = song, "loading"
	pcall(function() sound:Stop() end)
	emit()
	task.spawn(function()
		local asset, err = resolveAudio(song)
		if tok ~= Player.token then return end
		local function fail(why)
			Player.failures += 1
			Player.state = "stopped"; emit()
			notify("Playback failed", tostring(song.title) .. " - " .. tostring(why))
			if Player.failures < 3 then task.defer(Player.advance, 1, true) end
		end
		if not asset then return fail(err or "no asset") end
		sound.SoundId = asset
		task.wait()
		local t0 = os.clock()
		while not sound.IsLoaded and os.clock() - t0 < 12 do
			task.wait(0.1)
			if tok ~= Player.token then return end
		end
		if not sound.IsLoaded then return fail("load timeout") end
		sound.TimePosition = 0
		sound:Play()
		Player.failures, Player.state = 0, "playing"
		emit()
	end)
	Player.refreshExternal()
end
function Player.setQueue(songs, startIdx, ctx)
	if #songs == 0 then return end
	Player.queue, Player.ctx, Player.history = songs, ctx, {}
	Player.rebuildOrder(startIdx)
	Player.load(songs[startIdx])
end
function Player.pickNext()
	local cur = Player.current
	local pool = {}
	for _, s in ipairs(Lib.allMySongs()) do if not cur or s.id ~= cur.id then pool[#pool + 1] = s end end
	local ownCount = #pool
	for _, s in ipairs(Player.external) do
		if s.owner_id ~= USER_ID and (not cur or s.id ~= cur.id) then pool[#pool + 1] = s end
	end
	local extCount = #pool - ownCount
	return pickWeighted(pool, function(s) return songWeight(s.owner_id == USER_ID, ownCount, extCount) end, math.random)
end
function Player.advance(dir, auto)
	if not Player.current then return end
	if auto and Player.repeatOne then sound.TimePosition = 0; sound:Play(); Player.state = "playing"; emit() return end
	local n = #Player.order
	if dir < 0 then
		if sound.TimePosition > 3 then sound.TimePosition = 0 return end
		local prev = table.remove(Player.history)
		if prev then Player.load(prev, true) return end
		if n > 0 and (Player.pos > 1 or Player.repeatPlaylist) then
			Player.pos = Player.pos > 1 and Player.pos - 1 or n
			Player.load(Player.queue[Player.order[Player.pos]])
		end
		return
	end
	if Player.repeatPlaylist and n > 0 then
		Player.pos = Player.pos % n + 1
		Player.load(Player.queue[Player.order[Player.pos]]) return
	end
	-- Repeat Playlist OFF: weighted random, own songs favoured (CONFIG.OWN_WEIGHT vs EXTERNAL_WEIGHT)
	local pick = Player.pickNext()
	if pick then Player.load(pick) return end
	if Player.pos < n then Player.pos += 1; Player.load(Player.queue[Player.order[Player.pos]])
	else Player.state = "stopped"; emit() end
end
function Player.toggle()
	if Player.state == "playing" then sound:Pause(); Player.state = "paused"
	elseif Player.state == "paused" then sound:Resume(); Player.state = "playing"
	elseif Player.current then Player.load(Player.current, true) end
	emit()
end
function Player.setShuffle(v)
	Player.shuffle = v
	local idx = Player.order[Player.pos]
	if idx then Player.rebuildOrder(idx) end
	emit()
end
function Player.setRepeatOne(v) Player.repeatOne = v; if v then Player.repeatPlaylist = false end emit() end
function Player.setRepeatPlaylist(v) Player.repeatPlaylist = v; if v then Player.repeatOne = false end emit() end
function Player.seek(ratio) if sound.TimeLength > 0 then sound.TimePosition = math.clamp(ratio, 0, 1) * sound.TimeLength end end
track(sound.Ended:Connect(function() if Player.state == "playing" then Player.advance(1, true) end end))

--========================== 11. SHOOTING STARS ==========================
local Stars = {}
function Stars.stop()
	if Stars.conn then Stars.conn:Disconnect(); Stars.conn = nil end
	if Stars.layer then for _, c in ipairs(Stars.layer:GetChildren()) do c:Destroy() end end
end
function Stars.start(layer)
	Stars.stop()
	Stars.layer = layer
	local list, acc, nextSpawn = {}, 0, 0
	Stars.conn = RunService.Heartbeat:Connect(function(dt)
		acc += dt
		local size = layer.AbsoluteSize
		if acc >= nextSpawn and #list < 7 and size.X > 0 then
			acc, nextSpawn = 0, 0.35 + math.random() * 0.9
			local ang = math.rad(24 + math.random() * 18)
			local speed = 380 + math.random() * 260
			local f = new("Frame", { BackgroundColor3 = Color3.fromRGB(255, 236, 190), BorderSizePixel = 0,
				Size = UDim2.fromOffset(60 + math.random() * 50, 2), Rotation = math.deg(ang), ZIndex = 1 }, layer)
			new("UIGradient", { Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(1, 0) }) }, f)
			list[#list + 1] = { f = f, t = 0, x0 = math.random() * size.X * 0.9, y0 = -10,
				vx = math.cos(ang) * speed, vy = math.sin(ang) * speed, life = (size.Y + 60) / (math.sin(ang) * speed) }
		end
		for i = #list, 1, -1 do
			local s = list[i]
			s.t += dt
			if s.t >= s.life then s.f:Destroy(); table.remove(list, i)
			else s.f.Position = UDim2.fromOffset(s.x0 + s.vx * s.t, s.y0 + s.vy * s.t) end
		end
	end)
end
track(Stars.stop)

--========================== 12. HUB WINDOW ==========================
local MusicUI = {}   -- filled in section 13
local Hub = {}
local WIN_MIN, WIN_MAX = Vector2.new(280, 210), Vector2.new(900, 760)
local SIDE_W, SESSION_H, TITLE_H = isMobile and 124 or 148, 122, 40

local winShadow = new("Frame", { Name = "HubShadow", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
	Size = isMobile and UDim2.fromScale(0.9, 0.86) or UDim2.fromScale(0.5, 0.62), BackgroundColor3 = Color3.fromRGB(52, 66, 128),
	BackgroundTransparency = 0.62, BorderSizePixel = 0, ZIndex = 0 }, root)
corner(winShadow, 20)
local win = new("Frame", { Name = "Hub", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
	Size = isMobile and UDim2.fromScale(0.9, 0.86) or UDim2.fromScale(0.5, 0.62), BackgroundColor3 = C.bg, BorderSizePixel = 0, ZIndex = 1 }, root)
-- Keep the window inside compact phone/tablet viewports while preserving manual resize on desktop.
local winConstraint = new("UISizeConstraint", { MinSize = Vector2.new(WIN_MIN.X, TITLE_H), MaxSize = WIN_MAX }, win)
corner(win, 16)
local winOutline = stroke(win, C.gold, 1.7, 0.18)
local outlineGradient = new("UIGradient", { Color = ColorSequence.new({ ColorSequenceKeypoint.new(0, C.gold), ColorSequenceKeypoint.new(0.48, C.crimson), ColorSequenceKeypoint.new(1, C.gold) }), Rotation = 0 }, winOutline)
local outlineSpin = TweenService:Create(outlineGradient, TweenInfo.new(9, Enum.EasingStyle.Linear, Enum.EasingDirection.InOut, -1), { Rotation = 360 })
outlineSpin:Play(); track(function() outlineSpin:Cancel() end)
cornerAccents(win)
local ambientLayer = new("Frame", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ClipsDescendants = true, ZIndex = 0 }, win)
local orbA = new("Frame", { BackgroundColor3 = C.crimson, BackgroundTransparency = 0.82, BorderSizePixel = 0, Position = UDim2.new(-0.12, 0, -0.18, 0), Size = UDim2.fromOffset(210, 210), ZIndex = 0 }, ambientLayer)
local orbB = new("Frame", { BackgroundColor3 = C.gold, BackgroundTransparency = 0.87, BorderSizePixel = 0, Position = UDim2.new(0.72, 0, 0.58, 0), Size = UDim2.fromOffset(190, 190), ZIndex = 0 }, ambientLayer)
corner(orbA, 120); corner(orbB, 110)
new("UIGradient", { Rotation = 35, Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.08), NumberSequenceKeypoint.new(1, 0.8) }) }, orbA)
new("UIGradient", { Rotation = 210, Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.12), NumberSequenceKeypoint.new(1, 0.86) }) }, orbB)
local orbTweenA = TweenService:Create(orbA, TweenInfo.new(8, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Position = UDim2.new(0.02, 0, -0.05, 0) })
local orbTweenB = TweenService:Create(orbB, TweenInfo.new(10, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Position = UDim2.new(0.62, 0, 0.42, 0) })
orbTweenA:Play(); orbTweenB:Play()
track(function() orbTweenA:Cancel(); orbTweenB:Cancel() end)
local shadowSync = function() winShadow.AnchorPoint = win.AnchorPoint; winShadow.Position = win.Position; winShadow.Size = win.Size end
track(win:GetPropertyChangedSignal("Position"):Connect(shadowSync))
track(win:GetPropertyChangedSignal("Size"):Connect(shadowSync))
local winScale = new("UIScale", { Scale = 1 }, win)
local frameInner = new("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(5, 5), Size = UDim2.new(1, -10, 1, -10), ZIndex = 0 }, win)
corner(frameInner, 9); stroke(frameInner, C.gold, 1, 0.78)

local titleBar = new("Frame", { BackgroundColor3 = C.panel, Size = UDim2.new(1, 0, 0, TITLE_H), Active = true, ZIndex = 2 }, win)
corner(titleBar, 14)
new("UIGradient", { Rotation = 0, Color = ColorSequence.new(Color3.fromRGB(27, 33, 61), C.panel) }, titleBar)
new("Frame", { BackgroundColor3 = C.gold, BackgroundTransparency = 0.38, BorderSizePixel = 0, Position = UDim2.new(0, 10, 1, -1), Size = UDim2.new(1, -20, 0, 1) }, titleBar)
local logo = new("Frame", { BackgroundColor3 = C.crimson, Position = UDim2.fromOffset(10, 7), Size = UDim2.fromOffset(26, 26) }, titleBar)
corner(logo, 8); stroke(logo, C.gold, 1.2, 0.25)
local logoGradient = new("UIGradient", { Rotation = 35, Color = ColorSequence.new(C.crimson, C.gold) }, logo)
local logoSpin = TweenService:Create(logoGradient, TweenInfo.new(5, Enum.EasingStyle.Linear, Enum.EasingDirection.InOut, -1), { Rotation = 395 })
logoSpin:Play(); track(function() logoSpin:Cancel() end)
label(logo, { Text = "乐", Size = 15, Bold = true, Color = C.gold, Dim = UDim2.fromScale(1, 1), AlignX = Enum.TextXAlignment.Center })
label(titleBar, { Text = CONFIG.HUB_TITLE, Size = 15, Bold = true, Pos = UDim2.fromOffset(44, 4), Dim = UDim2.new(1, -170, 0, 18) })
label(titleBar, { Text = "music · social · cloud", Size = 10, Color = C.sub, Pos = UDim2.fromOffset(44, 21), Dim = UDim2.new(1, -170, 0, 14) })
makeDraggable(titleBar, win)

local body = new("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(0, TITLE_H), Size = UDim2.new(1, 0, 1, -TITLE_H), ClipsDescendants = true }, win)
local side = new("Frame", { BackgroundColor3 = C.panel, BackgroundTransparency = 0.22, Size = UDim2.new(0, SIDE_W, 1, 0), BorderSizePixel = 0 }, body)
local sideDivider = new("Frame", { BackgroundColor3 = C.gold, BackgroundTransparency = 0.48, BorderSizePixel = 0, Position = UDim2.fromOffset(SIDE_W, 8), Size = UDim2.new(0, 1, 1, -16) }, body)
local main = new("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(SIDE_W + 1, 0), Size = UDim2.new(1, -(SIDE_W + 1), 1, 0) }, body)

local nav = new("ScrollingFrame", { BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 2, Position = UDim2.fromOffset(6, 8),
	Size = UDim2.new(1, -12, 1, -SESSION_H - 18), AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new() }, side)
listLayout(nav, 4)

-- session card (avatar / place / FPS / ping)
local session = new("Frame", { BackgroundColor3 = C.row, BackgroundTransparency = 0.2, Position = UDim2.new(0, 6, 1, -SESSION_H - 6),
	Size = UDim2.new(1, -12, 0, SESSION_H) }, side)
corner(session, 10); stroke(session, C.gold, 1, 0.7)
local avatar = new("ImageLabel", { BackgroundColor3 = C.bg, Image = Icons.user, Position = UDim2.fromOffset(8, 8), Size = UDim2.fromOffset(30, 30) }, session)
corner(avatar, 15); stroke(avatar, C.crimson, 1.5, 0.2)
label(session, { Text = LP.DisplayName, Size = 11, Bold = true, Pos = UDim2.fromOffset(44, 7), Dim = UDim2.new(1, -50, 0, 16) })
label(session, { Text = "@" .. LP.Name, Size = 10, Color = C.sub, Pos = UDim2.fromOffset(44, 23), Dim = UDim2.new(1, -50, 0, 14) })
ico(session, "map-pin", 14, UDim2.fromOffset(9, 46), C.yellow)
local placeLbl = label(session, { Text = game.Name, Size = 11, Bold = true, Pos = UDim2.fromOffset(28, 43), Dim = UDim2.new(1, -34, 0, 16) })
label(session, { Text = "ID " .. tostring(game.PlaceId), Size = 10, Color = C.sub, Pos = UDim2.fromOffset(28, 59), Dim = UDim2.new(1, -34, 0, 14) })
local fpsIcon = ico(session, "gauge", 14, UDim2.fromOffset(9, 80), C.green)
local fpsLbl = label(session, { Text = "FPS -", Size = 11, Bold = true, Color = C.sub, Pos = UDim2.fromOffset(28, 78), Dim = UDim2.new(1, -34, 0, 16) })
local pingIcon = ico(session, "wifi", 14, UDim2.fromOffset(9, 100), C.green)
local pingLbl = label(session, { Text = "Ping -", Size = 11, Bold = true, Color = C.sub, Pos = UDim2.fromOffset(28, 98), Dim = UDim2.new(1, -34, 0, 16) })
task.spawn(function()
	local ok, url = pcall(Players.GetUserThumbnailAsync, Players, LP.UserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size100x100)
	if ok and url ~= "" and avatar.Parent then avatar.Image = url end
	if game.PlaceId > 0 then
		local ok2, info = pcall(function() return MarketplaceService:GetProductInfo(game.PlaceId) end)
		if ok2 and info and placeLbl.Parent then placeLbl.Text = info.Name end
	end
end)
local adaptiveTabUI = {}
local function responsiveHub()
	local compact = win.AbsoluteSize.X < 560
	SIDE_W = compact and 54 or 148
	side.Size = UDim2.new(0, SIDE_W, 1, 0)
	sideDivider.Position = UDim2.fromOffset(SIDE_W, 8)
	main.Position = UDim2.fromOffset(SIDE_W + 1, 0)
	main.Size = UDim2.new(1, -(SIDE_W + 1), 1, 0)
	nav.Size = UDim2.new(1, -12, 1, -SESSION_H - 18)
	session.Visible = not compact and win.AbsoluteSize.Y >= 330
	for _, item in ipairs(adaptiveTabUI) do
		item.label.Visible = not compact
		item.icon.AnchorPoint = compact and Vector2.new(0.5, 0.5) or Vector2.zero
		item.icon.Position = compact and UDim2.fromScale(0.5, 0.5) or UDim2.fromOffset(10, 9)
	end
end
win:GetPropertyChangedSignal("AbsoluteSize"):Connect(responsiveHub)
win:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitSession)
fitSession(); task.defer(responsiveHub)

local pageTitle = label(main, { Text = "", Size = 19, Bold = true, Pos = UDim2.fromOffset(12, 8), Dim = UDim2.new(1, -24, 0, 26) })
new("Frame", { BackgroundColor3 = C.crimson, BorderSizePixel = 0, Position = UDim2.fromOffset(12, 36), Size = UDim2.fromOffset(34, 2) }, main)

-- tabs
local tabs, activeTab = {}, nil
local function standardRow(page, o) -- standard button with faint fingerprint
	local b = btn(page, { Size = UDim2.new(1, -6, 0, 46), Color = C.row, Stroke = C.gold, Callback = o.Callback, Order = o.Order })
	local fp = ico(b, "fingerprint", 40, UDim2.new(1, -8, 0.5, 0), C.gold, Vector2.new(1, 0.5))
	fp.ImageTransparency = 0.9; fp.ZIndex = 1
	local left = 12
	if o.Icon then ico(b, o.Icon, 18, UDim2.fromOffset(12, 14), C.gold).ZIndex = 2; left = 38 end
	label(b, { Text = o.Name, Size = 13, Bold = true, Pos = UDim2.fromOffset(left, o.Description and 5 or 14), Dim = UDim2.new(1, -left - 56, 0, 18), Z = 2 })
	if o.Description then label(b, { Text = o.Description, Size = 11, Color = C.sub, Pos = UDim2.fromOffset(left, 24), Dim = UDim2.new(1, -left - 56, 0, 16), Z = 2 }) end
	return b
end
local function socialRow(page, o)
	local b = btn(page, { Size = UDim2.new(1, -6, 0, 52), Color = C.row, Stroke = C.crimson })
	local logoImg = new("ImageLabel", { BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromOffset(30, 26),
		Size = UDim2.fromOffset(30, 30), ImageColor3 = Color3.new(1, 1, 1), ZIndex = 2 }, b)
	local builtin = Icons[o.Icon]
	if builtin then logoImg.Image = builtin; logoImg.ImageColor3 = o.IconColor or C.text
	else task.spawn(function() local r = resolveImage(o.Icon); if r and logoImg.Parent then logoImg.Image = r end end) end
	label(b, { Text = o.Name, Size = 14, Bold = true, Pos = UDim2.fromOffset(56, 0), Dim = UDim2.new(1, -90, 1, 0), Z = 2 })
	ico(b, "chevron-right", 16, UDim2.new(1, -12, 0.5, 0), C.sub, Vector2.new(1, 0.5)).ZIndex = 2
	local spinning = false
	b.Activated:Connect(function()
		if spinning then return end
		spinning = true
		logoImg.Rotation = 0
		-- Quart InOut: slow -> fast -> slow
		local t = tw(logoImg, o.SpinDuration or 0.9, { Rotation = 360 }, Enum.EasingStyle.Quart, Enum.EasingDirection.InOut)
		t.Completed:Once(function()
			logoImg.Rotation = 0; spinning = false
			if o.Callback then local ok, e = pcall(o.Callback); if not ok then warnf(e) end end
		end)
	end)
	return b
end

function Hub:AddTab(name, iconName)
	local page = new("ScrollingFrame", { BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 3, ScrollBarImageColor3 = C.gold,
		Position = UDim2.fromOffset(12, 46), Size = UDim2.new(1, -20, 1, -54), AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(), Visible = false }, main)
	listLayout(page, 7)
	local tabBtn = btn(nav, { Size = UDim2.new(1, -4, 0, 34), Color = C.panel, Transparency = 0.2, Order = #tabs + 1 })
	local mark = new("Frame", { BackgroundColor3 = C.crimson, BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 8), Size = UDim2.fromOffset(3, 18) }, tabBtn)
	corner(mark, 2)
	local tabIcon = ico(tabBtn, iconName or "sparkles", 16, UDim2.fromOffset(10, 9), C.gold)
	local tabLabel = label(tabBtn, { Text = name, Size = 13, Pos = UDim2.fromOffset(34, 0), Dim = UDim2.new(1, -38, 1, 0) })
	adaptiveTabUI[#adaptiveTabUI + 1] = { icon = tabIcon, label = tabLabel }
	local tab = { Name = name, Page = page, Mark = mark }
	local order = 0
	local function nextOrder() order += 1 return order end
	function tab:Select()
		if activeTab == tab then return end
		if activeTab then activeTab.Page.Visible = false; tw(activeTab.Mark, 0.15, { BackgroundTransparency = 1 }) end
		activeTab = tab
		page.Visible = true; pageTitle.Text = name
		page.Position = UDim2.fromOffset(18, 46)
		tw(page, 0.25, { Position = UDim2.fromOffset(12, 46) }, Enum.EasingStyle.Quint)
		tw(mark, 0.15, { BackgroundTransparency = 0 })
	end
	tabBtn.Activated:Connect(function() tab:Select() end)
	function tab:AddButton(o) o.Order = nextOrder(); return standardRow(page, o) end
	function tab:AddSocialButton(o) local r = socialRow(page, o); r.LayoutOrder = nextOrder(); return r end
	function tab:AddNote(text)
		return label(page, { Text = text, Size = 12, Color = C.sub, Wrap = true, Dim = UDim2.new(1, -6, 0, 0), Auto = Enum.AutomaticSize.Y, Order = nextOrder() })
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
	local full = win.AbsoluteSize.Y
	if v then win:SetAttribute("fullH", full) end
	body.Visible = not v
	if grip then grip.Visible = not v end
	toTopLeft(win)
	if v then tw(win, 0.22, { Size = UDim2.fromOffset(win.AbsoluteSize.X, TITLE_H) }, Enum.EasingStyle.Quint)
	else tw(win, 0.24, { Size = UDim2.fromOffset(win.AbsoluteSize.X, math.max(WIN_MIN.Y, win:GetAttribute("fullH") or 360)) }, Enum.EasingStyle.Quint) end
	tw(chevIcon, 0.2, { Rotation = v and 180 or 0 })
end
local function setHubVisible(v)
	hubVisible = v
	pill.Visible = not v
	if v then
			win.Visible = true; winShadow.Visible = true; winScale.Scale = 0.94
		tw(winScale, 0.22, { Scale = 1 }, Enum.EasingStyle.Back)
	else
		local t = tw(winScale, 0.16, { Scale = 0.94 }, Enum.EasingStyle.Quint)
		t.Completed:Once(function() if not hubVisible then win.Visible = false; winShadow.Visible = false; winScale.Scale = 1 end end)
	end
end
local _, ci = iconBtn(titleBar, "chevron-up", 28, UDim2.new(1, -100, 0, 6), function() setCollapsed(not collapsed) end, { Radius = 8, Scale = 0.55 })
chevIcon = ci
iconBtn(titleBar, "minus", 28, UDim2.new(1, -68, 0, 6), function() setHubVisible(false) end, { Radius = 8, Scale = 0.55 })
iconBtn(titleBar, "x", 28, UDim2.new(1, -36, 0, 6), function() Hub:Destroy() end, { Radius = 8, Scale = 0.55, Color = C.crimsonDim })

pill = btn(root, { Text = CONFIG.HUB_TITLE .. "  ▾", Size = UDim2.fromOffset(150, 34), Position = UDim2.new(0.5, 0, 0, 10), Anchor = Vector2.new(0.5, 0),
	Color = C.panel, Stroke = C.gold, Radius = 17, Z = 25, Callback = function() setHubVisible(true) end })
pill.Visible = false

-- resize handle (bottom-right): mouse + touch
grip = new("TextButton", { Text = "", AutoButtonColor = false, BackgroundTransparency = 1, AnchorPoint = Vector2.new(1, 1),
	Position = UDim2.new(1, -2, 1, -2), Size = UDim2.fromOffset(28, 28), ZIndex = 40 }, win)
local gi = ico(grip, "chevron-down", 14, CENTER, C.gold, Vector2.new(0.5, 0.5)); gi.Rotation = -45; gi.ZIndex = 41
makeResizable(grip, win, WIN_MIN, WIN_MAX)

track(UIS.InputBegan:Connect(function(i, processed)
	if not processed and i.KeyCode == CONFIG.TOGGLE_KEY then setHubVisible(not hubVisible) end
end))

--========================== 13. MUSIC UI ==========================
local HEADER_H, MINI_H = 52, 64
local mwin = new("Frame", { Name = "Music", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
	Size = isMobile and UDim2.fromScale(0.96, 0.92) or UDim2.fromScale(0.86, 0.86), BackgroundColor3 = C.bg, BorderSizePixel = 0,
	ClipsDescendants = true, Visible = false, ZIndex = 10 }, root)
local musicConstraint = new("UISizeConstraint", { MinSize = Vector2.new(300, 260), MaxSize = Vector2.new(940, 720) }, mwin)
corner(mwin, 18)
local musicOutline = stroke(mwin, C.gold, 1.6, 0.18)
local musicOutlineGradient = new("UIGradient", { Color = ColorSequence.new({ ColorSequenceKeypoint.new(0, C.gold), ColorSequenceKeypoint.new(0.5, C.crimson), ColorSequenceKeypoint.new(1, C.gold) }), Rotation = 0 }, musicOutline)
local musicOutlineSpin = TweenService:Create(musicOutlineGradient, TweenInfo.new(11, Enum.EasingStyle.Linear, Enum.EasingDirection.InOut, -1), { Rotation = 360 })
musicOutlineSpin:Play(); track(function() musicOutlineSpin:Cancel() end)
new("UIGradient", { Rotation = 110, Color = ColorSequence.new(Color3.fromRGB(17, 30, 54), C.bg) }, mwin)
local musicScale = new("UIScale", { Scale = 1 }, mwin)
local function updateViewportLayout()
	local viewport = root.AbsoluteSize
	local maxW, maxH = math.max(220, viewport.X - 12), math.max(TITLE_H, viewport.Y - 12)
	local winMinW = math.min(WIN_MIN.X, math.max(220, viewport.X - 24))
	local winMaxW = math.max(winMinW, math.min(WIN_MAX.X, maxW))
	local winMaxH = math.max(TITLE_H, math.min(WIN_MAX.Y, maxH))
	winConstraint.MinSize = Vector2.new(winMinW, TITLE_H)
	winConstraint.MaxSize = Vector2.new(winMaxW, winMaxH)
	local musicMinW = math.min(300, math.max(220, viewport.X - 24))
	local musicMinH = math.min(260, math.max(200, viewport.Y - 24))
	musicConstraint.MinSize = Vector2.new(musicMinW, musicMinH)
	musicConstraint.MaxSize = Vector2.new(math.max(musicMinW, math.min(940, maxW)), math.max(musicMinH, math.min(720, maxH)))
	musicScale.Scale = math.clamp(viewport.X / 420, 0.76, 1)
	responsiveHub()
end
track(root:GetPropertyChangedSignal("AbsoluteSize"):Connect(updateViewportLayout))
task.defer(updateViewportLayout)
local starLayer = new("Frame", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ClipsDescendants = true, ZIndex = 1 }, mwin)

local header = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, HEADER_H), ZIndex = 2 }, mwin)
local views, currentView, lastView = {}, "home", "home"
local showView
local homeBtn = iconBtn(header, "house", 40, UDim2.fromOffset(12, 6), function() showView("home") end, { Color = C.text, IconColor = Color3.new(0, 0, 0), Hover = Color3.new(1, 1, 1) })
local globeBtn = iconBtn(header, "globe", 40, UDim2.fromOffset(58, 6), function() showView("global") end, { Color = C.row })
label(header, { Text = "TOXIC / MUSIC", Size = 15, Bold = true, Color = C.gold, Pos = UDim2.fromOffset(110, 0), Dim = UDim2.new(1, -350, 1, 0) })
local spotifyHeaderBtn = iconBtn(header, "music-2", 36, UDim2.new(1, -180, 0, 8), function() showView("spotify") end, { Color = Color3.fromRGB(27, 101, 68), Hover = Color3.fromRGB(35, 137, 91), IconColor = Color3.fromRGB(175, 255, 214) })
iconBtn(header, "x", 36, UDim2.new(1, -48, 0, 8), function() MusicUI.Close() end, { Color = C.crimsonDim })
local function modal(titleText)
	local overlay = new("TextButton", { Text = "", AutoButtonColor = false, BackgroundColor3 = Color3.new(), BackgroundTransparency = 0.4,
		Size = UDim2.fromScale(1, 1), ZIndex = 20 }, mwin)
	local box = new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = CENTER, Size = UDim2.new(0.92, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y, BackgroundColor3 = C.panel, ZIndex = 21 }, overlay)
	new("UISizeConstraint", { MaxSize = Vector2.new(380, 9999) }, box)
	corner(box, 12); stroke(box, C.gold, 1, 0.4); pad(box, 14); listLayout(box, 8)
	label(box, { Text = titleText, Size = 16, Bold = true, Color = C.gold, Dim = UDim2.new(1, 0, 0, 22), Z = 22 })
	local function close() overlay:Destroy() end
	local function field(placeholder, default)
		local tb = new("TextBox", { BackgroundColor3 = C.row, TextColor3 = C.text, PlaceholderColor3 = Color3.fromRGB(110, 104, 100), Text = default or "",
			PlaceholderText = placeholder, ClearTextOnFocus = false, Font = Enum.Font.Gotham, TextSize = 13, TextXAlignment = Enum.TextXAlignment.Left,
			Size = UDim2.new(1, 0, 0, 34), ZIndex = 22 }, box)
		corner(tb, 8); pad(tb, 10, 0); stroke(tb, C.gold, 1, 0.75)
		return tb
	end
	return box, close, field
end
local function segmented(box, a, b, onChange)
	local row = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 32), ZIndex = 22 }, box)
	local sel = 1
	local btns = {}
	local function paint() for i, x in ipairs(btns) do x.BackgroundColor3 = i == sel and C.crimson or C.row end end
	for i, name in ipairs({ a, b }) do
		btns[i] = btn(row, { Text = name, Size = UDim2.new(0.5, -3, 1, 0), Position = UDim2.new((i - 1) * 0.5, i == 2 and 3 or 0, 0, 0), Z = 22,
			Callback = function() sel = i; paint(); onChange(i) end, Color = C.row })
	end
	paint()
	return function() return sel end
end

-- pages
local bodyM = new("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(0, HEADER_H), Size = UDim2.new(1, 0, 1, -HEADER_H), ZIndex = 2 }, mwin)
local function mkScroll(name)
	local s = new("ScrollingFrame", { Name = name, BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 3, ScrollBarImageColor3 = C.gold,
		Position = UDim2.fromOffset(12, 0), Size = UDim2.new(1, -24, 1, 0), AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new(), Visible = false }, bodyM)
	views[name] = s
	return s
end
local function mkGrid(parent, cellH, minW)
	local g = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, -6, 0, 0), AutomaticSize = Enum.AutomaticSize.Y }, parent)
	local layout = new("UIGridLayout", { CellSize = UDim2.new(0.5, -8, 0, cellH), CellPadding = UDim2.fromOffset(8, 8), SortOrder = Enum.SortOrder.LayoutOrder }, g)
	local function upd()
		local cols = math.max(1, math.floor((g.AbsoluteSize.X > 0 and g.AbsoluteSize.X or 400) / minW))
		layout.CellSize = UDim2.new(1 / cols, -8, 0, cellH)
	end
	g:GetPropertyChangedSignal("AbsoluteSize"):Connect(upd); upd()
	return g
end
local function clearChildren(f) for _, c in ipairs(f:GetChildren()) do if c:IsA("GuiObject") then c:Destroy() end end end

local pageHome, pageGlobal, pageSpotify = mkScroll("home"), mkScroll("global"), mkScroll("spotify")
local pagePl = new("Frame", { Name = "playlist", BackgroundTransparency = 1, Position = UDim2.fromOffset(12, 0), Size = UDim2.new(1, -24, 1, 0), Visible = false }, bodyM)
views.playlist = pagePl
listLayout(pageHome, 10); listLayout(pageGlobal, 10); listLayout(pageSpotify, 12)

-- Spotify Connect uses a server-side OAuth bridge. The Roblox client only keeps a per-install pairing secret.
local SpotifyAPI = {}
local spotifySession = { connection_id = "", connection_secret = "" }
local spotifySessionFile = ROOT_DIR .. "/spotify_session.json"
local function saveSpotifySession()
	if not CAP.write then return false end
	mkdir(ROOT_DIR)
	local ok = pcall(writefile, spotifySessionFile, HttpService:JSONEncode(spotifySession))
	return ok
end
local function loadSpotifySession()
	if not (CAP.write and isfile(spotifySessionFile)) then return end
	local ok, value = pcall(function() return HttpService:JSONDecode(readfile(spotifySessionFile)) end)
	if ok and type(value) == "table" and type(value.connection_id) == "string" and type(value.connection_secret) == "string" then
		spotifySession.connection_id, spotifySession.connection_secret = value.connection_id, value.connection_secret
	end
end
local function clearSpotifySession()
	spotifySession.connection_id, spotifySession.connection_secret = "", ""
	if CAP.write then
		if delfile then pcall(delfile, spotifySessionFile)
		else pcall(writefile, spotifySessionFile, "{}") end
	end
end
local function spotifyRequest(action, extra)
	if not CAP.request then return false, "This executor does not provide request/http_request." end
	if not validHttps(CONFIG.SPOTIFY_BRIDGE_URL) then return false, "Set CONFIG.SPOTIFY_BRIDGE_URL to your deployed Supabase Edge Function URL first." end
	local body = { action = action, connection_id = spotifySession.connection_id, connection_secret = spotifySession.connection_secret }
	if type(extra) == "table" then for k, v in pairs(extra) do body[k] = v end end
	local ok, res = pcall(httpRequest, { Url = CONFIG.SPOTIFY_BRIDGE_URL, Method = "POST",
		Headers = { ["Content-Type"] = "application/json", ["apikey"] = CONFIG.SUPABASE_ANON_KEY }, Body = HttpService:JSONEncode(body) })
	if not ok or type(res) ~= "table" then return false, tostring(res) end
	local status = tonumber(res.StatusCode) or 0
	local good = res.Success
	if good == nil then good = status >= 200 and status < 300 end
	local decoded
	if type(res.Body) == "string" and res.Body ~= "" then
		local parsed, value = pcall(function() return HttpService:JSONDecode(res.Body) end)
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
	local t = btn(parent, { Size = UDim2.fromOffset(100, 56), Color = Color3.fromRGB(44, 40, 44), Transparency = 0.1, Callback = function() openPlaylist(pl, o.from) end })
	local cf, img = coverBox(t, o.compact and 56 or 64, UDim2.new(), nil)
	cf.Size = UDim2.new(0, o.compact and 56 or 64, 1, 0)
	setImage(img, pl.cover)
	label(t, { Text = pl.name, Size = 13, Bold = true, Pos = UDim2.fromOffset(72, o.compact and 0 or 8), Dim = UDim2.new(1, -(o.heart and 112 or 80), 0, o.compact and 56 or 22), Z = 3 })
	if not o.compact then
		label(t, { Text = "by " .. tostring(pl.creator_name or "?") .. (pl.is_public and "" or "  · private"), Size = 11, Color = C.sub,
			Pos = UDim2.fromOffset(72, 32), Dim = UDim2.new(1, -112, 0, 16), Z = 3 })
	elseif pl.is_public then
		ico(t, "globe", 14, UDim2.new(1, -22, 0.5, 0), C.gold, Vector2.new(0, 0.5)).ZIndex = 3
	end
	if o.heart and pl.owner_id ~= USER_ID then
		local hb, hi = iconBtn(t, "heart", 34, UDim2.new(1, -40, 0.5, 0), nil, { Color = C.row, Z = 4, Anchor = Vector2.new(0, 0.5) })
		local function paint() hi.ImageColor3 = Lib.isLiked(pl.id) and C.crimson or C.sub end
		paint()
		hb.Activated:Connect(function()
			task.spawn(function() Lib.toggleLike(pl); paint(); if o.onLikeChanged then o.onLikeChanged() end end)
		end)
	end
	return t
end

-- HOME
local chips = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 34), LayoutOrder = 1 }, pageHome)
listLayout(chips, 8, Enum.FillDirection.Horizontal)
local function chip(text, active, cb, order)
	return btn(chips, { Text = text, Size = UDim2.fromOffset(#text * 8 + 28, 32), Radius = 16, Order = order,
		Color = active and Color3.new(1, 1, 1) or Color3.fromRGB(46, 44, 48), TextColor = active and Color3.new(0, 0, 0) or C.text, Callback = cb })
end
local homeGrid = mkGrid(pageHome, 56, 230)
homeGrid.LayoutOrder = 2
local function refreshHome()
	clearChildren(homeGrid)
	for _, pl in ipairs(Lib.myPlaylists()) do playlistTile(homeGrid, pl, { compact = true, from = "home" }) end
end

local function uploadDialog()
	local box, close, field = modal("Upload song")
	local srcType = "url"
	local srcBox
	segmented(box, "External URL", "Roblox Music ID", function(i)
		srcType = i == 1 and "url" or "id"
		srcBox.PlaceholderText = i == 1 and "https://.../song.mp3 (mp3/ogg)" or "Music asset id (rbxassetid://123 or 123)"
	end)
	srcBox = field("https://.../song.mp3 (mp3/ogg)")
	local coverTb = field("Cover: https image link, Image ID or Decal ID (optional)")
	local titleTb = field("Song title")
	local plList, plIdx = Lib.myPlaylists(), 1
	local plBtn
	plBtn = btn(box, { Text = "Playlist: " .. plList[1].name .. "   ›", Size = UDim2.new(1, 0, 0, 32), Z = 22, Callback = function()
		plIdx = plIdx % #plList + 1
		plBtn.Text = "Playlist: " .. plList[plIdx].name .. "   ›"
	end })
	if not (CAP.request and CAP.write and CAP.asset) then
		label(box, { Text = "This executor lacks request/writefile/getcustomasset: External URL songs cannot be saved.", Size = 11, Color = C.yellow, Wrap = true,
			Dim = UDim2.new(1, 0, 0, 0), Auto = Enum.AutomaticSize.Y, Z = 22 })
	end
	local row = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 34), ZIndex = 22 }, box)
	btn(row, { Text = "Cancel", Size = UDim2.new(0.5, -4, 1, 0), Z = 22, Callback = close })
	btn(row, { Text = "Save", Size = UDim2.new(0.5, -4, 1, 0), Position = UDim2.new(0.5, 4, 0, 0), Color = C.crimson, Hover = C.crimsonDim, Z = 22, Callback = function()
		local song, err = Lib.addSong({ sourceType = srcType, source = srcBox.Text, cover = coverTb.Text, title = titleTb.Text, playlistId = plList[plIdx].id })
		if not song then notify("Cannot save", err) return end
		close(); refreshHome(); notify("Saved", song.title .. " -> " .. plList[plIdx].name)
	end })
end
local function newPlaylistDialog()
	local box, close, field = modal("New playlist")
	local nameTb = field("Playlist name")
	local coverTb = field("Cover: https image link, Image ID or Decal ID (optional)")
	local public = false
	local row = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 28), ZIndex = 22 }, box)
	label(row, { Text = "Public (songs inside become public too)", Size = 12, Color = C.sub, Dim = UDim2.new(1, -60, 1, 0), Z = 22 })
	local sw = btn(row, { Text = "", Size = UDim2.fromOffset(44, 24), Position = UDim2.new(1, 0, 0.5, 0), Anchor = Vector2.new(1, 0.5), Radius = 12, Z = 22 })
	local knob = new("Frame", { BackgroundColor3 = Color3.new(1, 1, 1), Size = UDim2.fromOffset(18, 18), Position = UDim2.fromOffset(3, 3), ZIndex = 23 }, sw)
	corner(knob, 9)
	sw.Activated:Connect(function()
		public = not public
		tw(knob, 0.14, { Position = UDim2.fromOffset(public and 23 or 3, 3) }); tw(sw, 0.14, { BackgroundColor3 = public and C.crimson or C.row })
	end)
	local brow = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 34), ZIndex = 22 }, box)
	btn(brow, { Text = "Cancel", Size = UDim2.new(0.5, -4, 1, 0), Z = 22, Callback = close })
	btn(brow, { Text = "Create", Size = UDim2.new(0.5, -4, 1, 0), Position = UDim2.new(0.5, 4, 0, 0), Color = C.crimson, Hover = C.crimsonDim, Z = 22, Callback = function()
		local pl, err = Lib.createPlaylist({ name = nameTb.Text, cover = coverTb.Text })
		if not pl then notify("Cannot create", err) return end
		close(); refreshHome()
		if public then task.spawn(function() local ok, e = Lib.setPublic(pl, true); if not ok then notify("Public sync", e) end; refreshHome() end) end
	end })
end

-- SPOTIFY CONNECT PAGE
local spotifyHero = new("Frame", { BackgroundColor3 = Color3.fromRGB(13, 34, 29), Size = UDim2.new(1, -6, 0, 158), LayoutOrder = 1, ClipsDescendants = true }, pageSpotify)
corner(spotifyHero, 18); stroke(spotifyHero, Color3.fromRGB(54, 196, 125), 1.2, 0.3)
new("UIGradient", { Rotation = 18, Color = ColorSequence.new(Color3.fromRGB(20, 91, 61), Color3.fromRGB(12, 24, 34)) }, spotifyHero)
local spotifyHalo = new("Frame", { BackgroundColor3 = Color3.fromRGB(51, 210, 126), BackgroundTransparency = 0.82, Size = UDim2.fromOffset(150, 150), Position = UDim2.new(1, -72, 0, -54), ZIndex = 1 }, spotifyHero)
corner(spotifyHalo, 80)
local haloTween = TweenService:Create(spotifyHalo, TweenInfo.new(3, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Position = UDim2.new(1, -110, 0, -34) })
haloTween:Play(); track(function() haloTween:Cancel() end)
label(spotifyHero, { Text = "SPOTIFY CONNECT", Size = 19, Bold = true, Color = Color3.fromRGB(180, 255, 211), Pos = UDim2.fromOffset(18, 18), Dim = UDim2.new(1, -36, 0, 28), Z = 3 })
label(spotifyHero, { Text = "Control music on your Spotify device from Toxic Hub.", Size = 12, Color = Color3.fromRGB(218, 239, 228), Pos = UDim2.fromOffset(18, 50), Dim = UDim2.new(1, -36, 0, 20), Z = 3 })
local spotifyStatusLabel = label(spotifyHero, { Text = "● NOT CONNECTED", Size = 12, Bold = true, Color = Color3.fromRGB(255, 212, 143), Pos = UDim2.fromOffset(18, 85), Dim = UDim2.new(1, -36, 0, 18), Z = 3 })
local spotifyNowLabel = label(spotifyHero, { Text = "Connect your account to see the current track.", Size = 11, Color = Color3.fromRGB(190, 210, 201), Pos = UDim2.fromOffset(18, 108), Dim = UDim2.new(1, -36, 0, 34), Wrap = true, Z = 3 })
local spotifyConnectRow = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, -6, 0, 38), LayoutOrder = 2 }, pageSpotify)
local spotifyConnectBtn = btn(spotifyConnectRow, { Text = "Connect Spotify", Size = UDim2.new(0.5, -5, 1, 0), Color = Color3.fromRGB(28, 145, 85), Hover = Color3.fromRGB(42, 171, 103), TextColor = Color3.new(1, 1, 1), Callback = function()
	task.spawn(function()
		local ok, result = SpotifyAPI:Connect()
		if not ok then spotifyStatusLabel.Text = "● BRIDGE NOT READY"; notify("Spotify", tostring(result), 6); return end
		spotifyStatusLabel.Text = "● AUTHORIZE IN YOUR BROWSER"
		spotifyNowLabel.Text = "The Spotify sign-in URL was copied. Open it in your browser, approve access, then return and press Check connection."
		if result.clipboard_copied then
			notify("Spotify sign-in", "Authorization link copied to clipboard.")
		else
			notify("Spotify sign-in URL", result.authorize_url, 12)
		end
		if not result.session_saved then notify("Spotify", "This executor cannot save the pairing locally. Keep this session open until you finish.", 6) end
	end)
end })
local spotifyCheckBtn = btn(spotifyConnectRow, { Text = "Check connection", Size = UDim2.new(0.5, -5, 1, 0), Position = UDim2.new(0.5, 10, 0, 0), Color = C.row, Callback = function()
	task.spawn(function()
		local ok, result = SpotifyAPI:Status()
		if not ok then spotifyStatusLabel.Text = "● NOT CONNECTED / OFFLINE"; spotifyNowLabel.Text = tostring(result); notify("Spotify", tostring(result)); return end
		local playing = result.is_playing and "PLAYING" or "CONNECTED"
		spotifyStatusLabel.Text = "● " .. playing .. (result.device_name and (" · " .. result.device_name) or "")
		spotifyNowLabel.Text = result.track and (result.track .. (result.artist and (" — " .. result.artist) or "")) or "Spotify is connected. Start playback on a Spotify device."
	end)
end })
local spotifyInput = new("TextBox", { BackgroundColor3 = C.row, TextColor3 = C.text, PlaceholderColor3 = C.sub, PlaceholderText = "Paste a Spotify track / album / playlist link", Text = "", ClearTextOnFocus = false,
	Font = Enum.Font.Gotham, TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left, Size = UDim2.new(1, -6, 0, 40), LayoutOrder = 3 }, pageSpotify)
corner(spotifyInput, 10); stroke(spotifyInput, C.gold, 1, 0.7); pad(spotifyInput, 12, 0)
local spotifyPlayBtn = btn(pageSpotify, { Text = "Play on Spotify", Size = UDim2.new(1, -6, 0, 38), Color = Color3.fromRGB(28, 145, 85), Hover = Color3.fromRGB(42, 171, 103), Order = 4, Callback = function()
	task.spawn(function()
		local ok, result = SpotifyAPI:Play(spotifyInput.Text)
		if not ok then notify("Spotify playback", tostring(result), 6) else notify("Spotify", "Playback request sent to your active device.") end
	end)
end })
local spotifyControlRow = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, -6, 0, 38), LayoutOrder = 5 }, pageSpotify)
listLayout(spotifyControlRow, 7, Enum.FillDirection.Horizontal)
btn(spotifyControlRow, { Text = "Previous", Size = UDim2.new(1/3, -5, 1, 0), Callback = function() task.spawn(function() local ok, err = SpotifyAPI:Previous(); if not ok then notify("Spotify", tostring(err)) end end) end })
btn(spotifyControlRow, { Text = "Pause", Size = UDim2.new(1/3, -5, 1, 0), Callback = function() task.spawn(function() local ok, err = SpotifyAPI:Pause(); if not ok then notify("Spotify", tostring(err)) end end) end })
btn(spotifyControlRow, { Text = "Next", Size = UDim2.new(1/3, -5, 1, 0), Callback = function() task.spawn(function() local ok, err = SpotifyAPI:Next(); if not ok then notify("Spotify", tostring(err)) end end) end })
local spotifyDisconnectBtn = btn(pageSpotify, { Text = "Disconnect this device", Size = UDim2.new(1, -6, 0, 34), Color = C.crimsonDim, Hover = C.crimson, Order = 6, Callback = function()
	task.spawn(function() SpotifyAPI:Disconnect(); spotifyStatusLabel.Text = "● DISCONNECTED"; spotifyNowLabel.Text = "This device has been disconnected from Spotify."; notify("Spotify", "Disconnected.") end)
end })
label(pageSpotify, { Text = "Note: Spotify playback comes from the Spotify app/device, not Roblox SoundService. Playback controls require Spotify Premium and an active Spotify device. The first connection also requires the Supabase bridge setup.",
	Size = 11, Color = C.sub, Wrap = true, Dim = UDim2.new(1, -8, 0, 0), Auto = Enum.AutomaticSize.Y, Order = 7 })
if CONFIG.SPOTIFY_BRIDGE_URL == "" then
	spotifyStatusLabel.Text = "● SETUP REQUIRED"
	spotifyNowLabel.Text = "Set SPOTIFY_BRIDGE_URL after deploying the included Supabase function."
end

chip("All", true, function() end, 1)
chip("Upload", false, uploadDialog, 2)
chip("New playlist", false, newPlaylistDialog, 3)
iconBtn(header, "upload", 36, UDim2.new(1, -136, 0, 8), uploadDialog, { Color = C.row })
iconBtn(header, "plus", 36, UDim2.new(1, -92, 0, 8), newPlaylistDialog, { Color = C.row })

-- GLOBAL
local searchBar = new("Frame", { BackgroundColor3 = Color3.fromRGB(36, 34, 38), Size = UDim2.new(1, -6, 0, 44), LayoutOrder = 1 }, pageGlobal)
corner(searchBar, 22); stroke(searchBar, C.gold, 1, 0.75)
ico(searchBar, "search", 18, UDim2.fromOffset(14, 13), C.sub)
local searchBox = new("TextBox", { BackgroundTransparency = 1, Position = UDim2.fromOffset(42, 0), Size = UDim2.new(1, -170, 1, 0), Text = "",
	PlaceholderText = "Search creator or playlist name...", PlaceholderColor3 = Color3.fromRGB(105, 100, 98), TextColor3 = C.text,
	ClearTextOnFocus = false, Font = Enum.Font.Gotham, TextSize = 14, TextXAlignment = Enum.TextXAlignment.Left }, searchBar)
new("Frame", { BackgroundColor3 = C.sub, BackgroundTransparency = 0.6, BorderSizePixel = 0, AnchorPoint = Vector2.new(1, 0.5),
	Position = UDim2.new(1, -108, 0.5, 0), Size = UDim2.fromOffset(1, 24) }, searchBar)
local storageBtn = btn(searchBar, { Text = "", Size = UDim2.fromOffset(98, 32), Position = UDim2.new(1, -6, 0.5, 0), Anchor = Vector2.new(1, 0.5), Radius = 16, Color = Color3.fromRGB(36, 34, 38) })
ico(storageBtn, "library", 16, UDim2.fromOffset(10, 8), C.gold)
label(storageBtn, { Text = "Storage", Size = 12, Bold = true, Pos = UDim2.fromOffset(32, 0), Dim = UDim2.new(1, -36, 1, 0) })
local globalStatus = label(pageGlobal, { Text = "Public playlists", Size = 12, Color = C.sub, Dim = UDim2.new(1, -6, 0, 18), Order = 2 })
local globalGrid = mkGrid(pageGlobal, 64, 300); globalGrid.LayoutOrder = 3
local storageMode, searchToken = false, 0

local function renderPlaylists(rows, status)
	clearChildren(globalGrid)
	globalStatus.Text = status
	for _, pl in ipairs(rows) do
		playlistTile(globalGrid, pl, { from = "global", heart = true, onLikeChanged = function() if storageMode then showView("global", true) end end })
	end
	if #rows == 0 then label(globalGrid, { Text = "Nothing here yet.", Size = 13, Color = C.sub }) end
end
local function loadGlobal()
	searchToken += 1
	local tok = searchToken
	if storageMode then
		renderPlaylists(Lib.likedList(), "Storage - liked playlists (cached)")
		if SB.enabled() then
			task.spawn(function()
				local ok, rows = Global.likes()
				if tok ~= searchToken or not ok or type(rows) ~= "table" then return end
				for _, r in ipairs(rows) do if type(r.playlists) == "table" then data.likes[r.playlist_id] = remotePlaylist(r.playlists) end end
				saveData(); renderPlaylists(Lib.likedList(), "Storage - liked playlists")
			end)
		end
		return
	end
	if not SB.enabled() then
		renderPlaylists({}, CAP.request and "Supabase not configured (set SUPABASE_URL / SUPABASE_ANON_KEY)" or "Executor has no request()")
		return
	end
	globalStatus.Text = "Loading..."
	task.spawn(function()
		local term = searchBox.Text
		local ok, rows = Global.search(term)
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
	storageBtn.BackgroundColor3 = storageMode and C.crimsonDim or Color3.fromRGB(36, 34, 38)
	loadGlobal()
end)

-- PLAYLIST DETAIL
local plHeader = new("Frame", { BackgroundColor3 = Color3.fromRGB(44, 30, 36), Size = UDim2.new(1, -6, 0, 132) }, pagePl)
corner(plHeader, 12); stroke(plHeader, C.gold, 1, 0.55)
local _, plCover = coverBox(plHeader, 96, UDim2.fromOffset(12, 12))
local plName = label(plHeader, { Text = "", Size = 20, Bold = true, Pos = UDim2.fromOffset(120, 10), Dim = UDim2.new(1, -170, 0, 26) })
local plMeta = label(plHeader, { Text = "", Size = 12, Color = C.sub, Pos = UDim2.fromOffset(120, 36), Dim = UDim2.new(1, -130, 0, 16) })
iconBtn(plHeader, "arrow-left", 32, UDim2.new(1, -42, 0, 8), function() showView(lastView) end, { Color = C.row, Scale = 0.55 })
local plControls = new("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(120, 62), Size = UDim2.new(1, -130, 0, 62) }, plHeader)
local plSongsList = new("ScrollingFrame", { BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 3, ScrollBarImageColor3 = C.gold,
	Position = UDim2.fromOffset(0, 140), Size = UDim2.new(1, 0, 1, -140), AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new() }, pagePl)
listLayout(plSongsList, 4)
local openState = { pl = nil, songs = {}, mine = false }
local shuffleBtns, repOneBtns, repAllBtns, playIcons = {}, {}, {}, {}

local renderPlaylistView
local function playFrom(idx) Player.setQueue(openState.songs, idx, openState.pl) end
local function buildControls()
	for _, c in ipairs(plControls:GetChildren()) do c:Destroy() end
	-- drop stale header buttons from the shared toggle lists (index 1 = playlist header, rest belong to the full player)
	local row1 = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 34) }, plControls)
	listLayout(row1, 8, Enum.FillDirection.Horizontal)
	iconBtn(row1, "play", 34, UDim2.new(), function() if #openState.songs > 0 then playFrom(Player.shuffle and math.random(#openState.songs) or 1) end end,
		{ Color = C.crimson, Hover = C.crimsonDim, Order = 1 })
	local sb = iconBtn(row1, "shuffle", 34, UDim2.new(), function() Player.setShuffle(not Player.shuffle) end, { Order = 2, Scale = 0.5 })
	local r1 = iconBtn(row1, "repeat-1", 34, UDim2.new(), function() Player.setRepeatOne(not Player.repeatOne) end, { Order = 3, Scale = 0.5 })
	local ra = iconBtn(row1, "repeat", 34, UDim2.new(), function() Player.setRepeatPlaylist(not Player.repeatPlaylist) end, { Order = 4, Scale = 0.5 })
	shuffleBtns[1], repOneBtns[1], repAllBtns[1] = sb, r1, ra
	local pl = openState.pl
	if openState.mine then
		local row2 = new("Frame", { BackgroundTransparency = 1, Position = UDim2.fromOffset(0, 38), Size = UDim2.new(1, 0, 0, 24) }, plControls)
		listLayout(row2, 8, Enum.FillDirection.Horizontal)
		local sw = btn(row2, { Text = "", Size = UDim2.fromOffset(44, 22), Radius = 11, Color = pl.is_public and C.crimson or C.row, Order = 1 })
		local knob = new("Frame", { BackgroundColor3 = Color3.new(1, 1, 1), Size = UDim2.fromOffset(16, 16), Position = UDim2.fromOffset(pl.is_public and 25 or 3, 3) }, sw)
		corner(knob, 8)
		label(row2, { Text = pl.is_public and "Public" or "Private", Size = 12, Color = C.sub, Dim = UDim2.fromOffset(60, 22), Order = 2 })
		local busy = false
		sw.Activated:Connect(function()
			if busy then return end
			busy = true
			task.spawn(function()
				local ok, err = Lib.setPublic(pl, not pl.is_public)
				if not ok then notify("Public sync", tostring(err)) end
				busy = false
				renderPlaylistView(); refreshHome()
			end)
		end)
		if not pl.system then
			btn(row2, { Text = "Delete", Size = UDim2.fromOffset(64, 22), Radius = 11, Color = C.crimsonDim, TextSize = 11, Order = 3, Callback = function()
				if Lib.deletePlaylist(pl.id) then refreshHome(); showView("home") end
			end })
		end
	elseif pl.owner_id ~= USER_ID then
		local hb, hi = iconBtn(row1, "heart", 34, UDim2.new(), nil, { Order = 5 })
		local function paint() hi.ImageColor3 = Lib.isLiked(pl.id) and C.crimson or C.text end
		paint()
		hb.Activated:Connect(function() task.spawn(function() Lib.toggleLike(pl); paint() end) end)
	end
end
function renderPlaylistView()
	local pl = openState.pl
	if not pl then return end
	plName.Text = pl.name
	plMeta.Text = string.format("by %s · %d songs · %s", tostring(pl.creator_name or "?"), #openState.songs, pl.is_public and "Public" or "Private")
	setImage(plCover, pl.cover)
	buildControls()
	if Player.listeners[1] then pcall(Player.listeners[1]) end -- repaint toggle states on the fresh header buttons
	clearChildren(plSongsList)
	for idx, s in ipairs(openState.songs) do
		local r = btn(plSongsList, { Size = UDim2.new(1, -6, 0, 50), Color = Color3.fromRGB(36, 33, 37), Order = idx, Callback = function() playFrom(idx) end })
		label(r, { Text = tostring(idx), Size = 12, Color = C.sub, Pos = UDim2.fromOffset(6, 0), Dim = UDim2.fromOffset(22, 50), AlignX = Enum.TextXAlignment.Center, Z = 2 })
		local _, img = coverBox(r, 38, UDim2.fromOffset(32, 6)); setImage(img, s.cover)
		label(r, { Text = s.title, Size = 13, Bold = true, Pos = UDim2.fromOffset(78, 6), Dim = UDim2.new(1, -130, 0, 20), Z = 2 })
		label(r, { Text = s.creator_name or "", Size = 11, Color = C.sub, Pos = UDim2.fromOffset(78, 26), Dim = UDim2.new(1, -130, 0, 16), Z = 2 })
		if openState.mine then
			local d = iconBtn(r, "trash", 30, UDim2.new(1, -38, 0.5, 0), nil, { Color = Color3.fromRGB(36, 33, 37), Anchor = Vector2.new(0, 0.5), Z = 3, Scale = 0.55 })
			d.Activated:Connect(function()
				if Lib.deleteSong(s.id) then openState.songs = Lib.songsOf(pl.id); renderPlaylistView(); refreshHome() end
			end)
		end
	end
	if #openState.songs == 0 then label(plSongsList, { Text = "No songs yet.", Size = 13, Color = C.sub }) end
end
function openPlaylist(pl, from)
	lastView = from or "home"
	openState.pl = pl
	openState.mine = pl.owner_id == USER_ID
	if openState.mine then
		openState.pl = Lib.findPlaylist(pl.id) or pl
		openState.songs = Lib.songsOf(pl.id)
		showView("playlist"); renderPlaylistView()
	else
		openState.songs = {}
		showView("playlist"); renderPlaylistView()
		plMeta.Text = "Loading songs..."
		task.spawn(function()
			local ok, rows = Global.songs(pl.id)
			if openState.pl ~= pl then return end
			if ok and type(rows) == "table" then openState.songs = rows
			else notify("Could not load songs", tostring(rows)) end
			renderPlaylistView()
		end)
	end
end

-- MINI PLAYER + FULL PLAYER
local mini = new("Frame", { BackgroundColor3 = Color3.fromRGB(40, 26, 32), Position = UDim2.new(0, 10, 1, -MINI_H - 8), Size = UDim2.new(1, -20, 0, MINI_H),
	Active = true, Visible = false, ZIndex = 6 }, mwin)
corner(mini, 12); stroke(mini, C.gold, 1, 0.5)
local miniCoverF, miniCover = coverBox(mini, 44, UDim2.fromOffset(10, 10)); miniCoverF.ZIndex = 7
local miniTitle = label(mini, { Text = "", Size = 13, Bold = true, Pos = UDim2.fromOffset(62, 10), Dim = UDim2.new(1, -200, 0, 20), Z = 7 })
local miniSub = label(mini, { Text = "", Size = 11, Color = C.sub, Pos = UDim2.fromOffset(62, 31), Dim = UDim2.new(1, -200, 0, 16), Z = 7 })
local miniBar = new("Frame", { BackgroundColor3 = C.row, BorderSizePixel = 0, Position = UDim2.new(0, 12, 1, -5), Size = UDim2.new(1, -24, 0, 3), ZIndex = 7 }, mini)
local miniFill = new("Frame", { BackgroundColor3 = C.crimson, BorderSizePixel = 0, Size = UDim2.fromScale(0, 1), ZIndex = 8 }, miniBar)
local function transportButtons(parent, size, x0, z)
	local p = iconBtn(parent, "skip-back", size, UDim2.new(1, x0, 0.5, -2), function() Player.advance(-1, false) end, { Color = Color3.fromRGB(40, 26, 32), Anchor = Vector2.new(0, 0.5), Z = z, Scale = 0.55 })
	local pl, pli = iconBtn(parent, "play", size + 4, UDim2.new(1, x0 + size + 4, 0.5, -2), function() Player.toggle() end, { Color = Color3.new(1, 1, 1), Hover = C.gold, IconColor = Color3.new(0, 0, 0), Anchor = Vector2.new(0, 0.5), Z = z, Scale = 0.55 })
	local n = iconBtn(parent, "skip-forward", size, UDim2.new(1, x0 + size * 2 + 12, 0.5, -2), function() Player.advance(1, false) end, { Color = Color3.fromRGB(40, 26, 32), Anchor = Vector2.new(0, 0.5), Z = z, Scale = 0.55 })
	return p, pl, pli, n
end
local _, _, miniPlayIcon = transportButtons(mini, 32, -128, 7)
playIcons[#playIcons + 1] = miniPlayIcon

local full = new("Frame", { BackgroundColor3 = C.bg, Position = UDim2.fromScale(0, 1), Size = UDim2.fromScale(1, 1), Visible = false, Active = true, ZIndex = 12, ClipsDescendants = true }, mwin)
local fullBg = new("ImageLabel", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ScaleType = Enum.ScaleType.Crop, ImageTransparency = 0.55, ZIndex = 12 }, full)
new("Frame", { BackgroundColor3 = Color3.new(), BackgroundTransparency = 0.45, BorderSizePixel = 0, Size = UDim2.fromScale(1, 1), ZIndex = 12 }, full)
local fullOpen = false
local function setFull(open)
	if open == fullOpen then return end
	fullOpen = open
	if open then
		full.Visible = true
		tw(full, 0.32, { Position = UDim2.fromScale(0, 0) }, Enum.EasingStyle.Quint)
	else
		local t = tw(full, 0.28, { Position = UDim2.fromScale(0, 1) }, Enum.EasingStyle.Quint)
		t.Completed:Once(function() if not fullOpen then full.Visible = false end end)
	end
end
iconBtn(full, "chevron-down", 36, UDim2.fromOffset(12, 10), function() setFull(false) end, { Color = C.row, Z = 14, Transparency = 0.3 })
label(full, { Text = "Now playing", Size = 13, Bold = true, Color = C.gold, Pos = UDim2.fromOffset(0, 10), Dim = UDim2.new(1, 0, 0, 36), AlignX = Enum.TextXAlignment.Center, Z = 13 })
local fullCoverF, fullCover = coverBox(full, 200, UDim2.new(0.5, 0, 0, 58), Vector2.new(0.5, 0)); fullCoverF.ZIndex = 13
local fullTitle = label(full, { Text = "", Size = 20, Bold = true, Anchor = Vector2.new(0, 1), Pos = UDim2.new(0, 22, 1, -146), Dim = UDim2.new(1, -44, 0, 28), Z = 13 })
local fullSub = label(full, { Text = "", Size = 13, Color = C.sub, Anchor = Vector2.new(0, 1), Pos = UDim2.new(0, 22, 1, -122), Dim = UDim2.new(1, -44, 0, 20), Z = 13 })
local fullTrack = new("Frame", { BackgroundColor3 = C.row, BorderSizePixel = 0, AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 22, 1, -98), Size = UDim2.new(1, -44, 0, 5), ZIndex = 13 }, full)
corner(fullTrack, 3)
local fullFill = new("Frame", { BackgroundColor3 = C.crimson, BorderSizePixel = 0, Size = UDim2.fromScale(0, 1), ZIndex = 14 }, fullTrack); corner(fullFill, 3)
local fullKnob = new("Frame", { BackgroundColor3 = Color3.new(1, 1, 1), AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0, 0.5), Size = UDim2.fromOffset(12, 12), ZIndex = 15 }, fullTrack); corner(fullKnob, 6)
local fullHit = new("TextButton", { Text = "", BackgroundTransparency = 1, AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(0, 0, 0.5, 0), Size = UDim2.new(1, 0, 0, 26), ZIndex = 16, AutoButtonColor = false }, fullTrack)
local tCur = label(full, { Text = "0:00", Size = 11, Color = C.sub, Anchor = Vector2.new(0, 1), Pos = UDim2.new(0, 22, 1, -84), Dim = UDim2.fromOffset(60, 16), Z = 13 })
local tEnd = label(full, { Text = "0:00", Size = 11, Color = C.sub, Anchor = Vector2.new(1, 1), Pos = UDim2.new(1, -22, 1, -84), Dim = UDim2.fromOffset(60, 16), AlignX = Enum.TextXAlignment.Right, Z = 13 })
local scrubbing = false
local function bindSeek(hit, trackF, onVisual)
	local active
	local function ratioOf(i) local w = trackF.AbsoluteSize.X; return w > 0 and math.clamp((i.Position.X - trackF.AbsolutePosition.X) / w, 0, 1) or 0 end
	hit.InputBegan:Connect(function(i) if isPointer(i) then active = i; scrubbing = true; onVisual(ratioOf(i)) end end)
	track(UIS.InputChanged:Connect(function(i) if active and isMove(i, active) then onVisual(ratioOf(i)) end end))
	track(UIS.InputEnded:Connect(function(i) if i == active then active = nil; scrubbing = false; Player.seek(ratioOf(i)) end end))
end
bindSeek(fullHit, fullTrack, function(r) fullFill.Size = UDim2.fromScale(r, 1); fullKnob.Position = UDim2.fromScale(r, 0.5) end)

local ctl = new("Frame", { BackgroundTransparency = 1, AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -22), Size = UDim2.new(1, -30, 0, 52), ZIndex = 13 }, full)
local ctlScale = new("UIScale", { Scale = 1 }, ctl)
listLayout(ctl, 7, Enum.FillDirection.Horizontal, Enum.HorizontalAlignment.Center)
local volState, volLevels, volIcons = 1, { 1, 0.5, 0 }, { "volume-2", "volume-1", "volume-x" }
local volIco
_, volIco = iconBtn(ctl, "volume-2", 40, UDim2.new(), function()
	volState = volState % 3 + 1; sound.Volume = volLevels[volState]; volIco.Image = Icons[volIcons[volState]]
end, { Color = C.row, Transparency = 0.3, Order = 1, Z = 14, Scale = 0.5 })
local fShuffle = iconBtn(ctl, "shuffle", 40, UDim2.new(), function() Player.setShuffle(not Player.shuffle) end, { Color = C.row, Transparency = 0.3, Order = 2, Z = 14, Scale = 0.5 })
iconBtn(ctl, "skip-back", 40, UDim2.new(), function() Player.advance(-1, false) end, { Color = C.row, Transparency = 0.3, Order = 3, Z = 14, Scale = 0.5 })
local _, fPlayIcon = iconBtn(ctl, "play", 52, UDim2.new(), function() Player.toggle() end, { Color = Color3.new(1, 1, 1), Hover = C.gold, IconColor = Color3.new(0, 0, 0), Order = 4, Z = 14, Scale = 0.5 })
iconBtn(ctl, "skip-forward", 40, UDim2.new(), function() Player.advance(1, false) end, { Color = C.row, Transparency = 0.3, Order = 5, Z = 14, Scale = 0.5 })
local fRepAll = iconBtn(ctl, "repeat", 40, UDim2.new(), function() Player.setRepeatPlaylist(not Player.repeatPlaylist) end, { Color = C.row, Transparency = 0.3, Order = 6, Z = 14, Scale = 0.5 })
local fRepOne = iconBtn(ctl, "repeat-1", 40, UDim2.new(), function() Player.setRepeatOne(not Player.repeatOne) end, { Color = C.row, Transparency = 0.3, Order = 7, Z = 14, Scale = 0.5 })
playIcons[#playIcons + 1] = fPlayIcon
shuffleBtns[#shuffleBtns + 1] = fShuffle; repAllBtns[#repAllBtns + 1] = fRepAll; repOneBtns[#repOneBtns + 1] = fRepOne
local function layoutFull()
	local sz = full.AbsoluteSize
	local s = math.clamp(math.min(sz.X * 0.55, sz.Y - 310), 0, 300)
	fullCoverF.Visible = s >= 80
	fullCoverF.Size = UDim2.fromOffset(s, s)
	ctlScale.Scale = math.clamp((sz.X - 26) / 360, 0.68, 1)
end
full:GetPropertyChangedSignal("AbsoluteSize"):Connect(layoutFull); layoutFull()

-- gestures: swipe up on mini / tap -> expand ; swipe down on full -> collapse
local function gesture(f, onUp, onDown, onTap)
	local active, y0, fired
	f.InputBegan:Connect(function(i) if isPointer(i) then active, y0, fired = i, i.Position.Y, false end end)
	track(UIS.InputChanged:Connect(function(i)
		if active and isMove(i, active) and not fired then
			local dy = i.Position.Y - y0
			if dy < -30 and onUp then fired = true; onUp() elseif dy > 60 and onDown then fired = true; onDown() end
		end
	end))
	track(UIS.InputEnded:Connect(function(i)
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
local function paintToggle(b, on) b.BackgroundColor3 = on and C.crimson or C.row; b.BackgroundTransparency = on and 0 or 0.3 end
local function syncPlayerUI()
	local s = Player.current
	mini.Visible = s ~= nil
	if not s and fullOpen then setFull(false) end
	relayout()
	if s then
		miniTitle.Text, miniSub.Text = s.title, s.creator_name or ""
		fullTitle.Text, fullSub.Text = s.title, s.creator_name or ""
		setImage(miniCover, s.cover); setImage(fullCover, s.cover); setImage(fullBg, s.cover)
	end
	local img = Icons[Player.state == "playing" and "pause" or "play"]
	for _, i in ipairs(playIcons) do i.Image = img end
	for _, b in ipairs(shuffleBtns) do if b.Parent then paintToggle(b, Player.shuffle) end end
	for _, b in ipairs(repOneBtns) do if b.Parent then paintToggle(b, Player.repeatOne) end end
	for _, b in ipairs(repAllBtns) do if b.Parent then paintToggle(b, Player.repeatPlaylist) end end
end
Player.listeners[#Player.listeners + 1] = syncPlayerUI

-- view switching
function showView(name, force)
	if name == "home" then refreshHome() end
	if name == "global" and (force or currentView ~= "global") then loadGlobal() end
	currentView = name
	for k, v in pairs(views) do v.Visible = (k == name) end
	for _, button in ipairs({ homeBtn, globeBtn, spotifyHeaderBtn }) do
		local active = (button == homeBtn and name == "home") or (button == globeBtn and name == "global") or (button == spotifyHeaderBtn and name == "spotify")
		button.BackgroundColor3 = active and Color3.fromRGB(226, 255, 242) or (button == spotifyHeaderBtn and Color3.fromRGB(27, 101, 68) or C.row)
		for _, c in ipairs(button:GetChildren()) do if c:IsA("ImageLabel") then c.ImageColor3 = active and Color3.fromRGB(7, 32, 22) or C.text end end
	end
end

-- open / close / toggle + progress loop
local musicOpen = false
function MusicUI.Open()
	if musicOpen then return end
	musicOpen = true
	mwin.Visible = true
	musicScale.Scale = 0.94
	tw(musicScale, 0.24, { Scale = 1 }, Enum.EasingStyle.Back)
	showView(currentView)
	Stars.start(starLayer)
	syncPlayerUI()
end
function MusicUI.Close()
	if not musicOpen then return end
	musicOpen = false
	Stars.stop()
	local t = tw(musicScale, 0.16, { Scale = 0.94 }, Enum.EasingStyle.Quint)
	t.Completed:Once(function() if not musicOpen then mwin.Visible = false; musicScale.Scale = 1 end end)
end
function MusicUI.Toggle() if musicOpen then MusicUI.Close() else MusicUI.Open() end end

local pAcc, fAcc, fCount = 0, 0, 0
track(RunService.Heartbeat:Connect(function(dt)
	fAcc += dt; fCount += 1; pAcc += dt
	if fAcc >= 0.5 then
		local rate = math.round(fCount / fAcc); fAcc, fCount = 0, 0
		if hubVisible and not collapsed then
			local col = rate >= 55 and C.green or (rate >= 30 and C.yellow or C.red)
			fpsLbl.Text, fpsLbl.TextColor3, fpsIcon.ImageColor3 = rate .. " FPS", col, col
			local okp, ms = pcall(function() return math.round(LP:GetNetworkPing() * 1000) end)
			if okp then
				local pc = ms < 80 and C.green or (ms < 150 and C.yellow or C.red)
				pingLbl.Text, pingLbl.TextColor3, pingIcon.ImageColor3 = "Ping " .. ms .. " ms", pc, pc
			end
		end
	end
	if pAcc >= 0.15 and musicOpen and Player.current then
		pAcc = 0
		local len, pos = sound.TimeLength, sound.TimePosition
		local r = len > 0 and math.clamp(pos / len, 0, 1) or 0
		miniFill.Size = UDim2.fromScale(r, 1)
		if fullOpen then
			tCur.Text, tEnd.Text = formatTime(pos), formatTime(len)
			if not scrubbing then fullFill.Size = UDim2.fromScale(r, 1); fullKnob.Position = UDim2.fromScale(r, 0.5) end
		end
	end
end))

--========================== 14. FLOATING PLAYER BUTTON (bottom-right, bobbing) ==========================
local floatBtn = new("ImageButton", { AutoButtonColor = false, BackgroundColor3 = C.crimson, AnchorPoint = Vector2.new(1, 1),
	Position = UDim2.new(1, -18, 1, -14), Size = UDim2.fromOffset(52, 52), ZIndex = 22, Image = "" }, root)
corner(floatBtn, 26); stroke(floatBtn, C.gold, 2, 0.2)
ico(floatBtn, "headphones", 26, CENTER, C.text, Vector2.new(0.5, 0.5)).ZIndex = 23
floatBtn.Activated:Connect(function() MusicUI.Toggle() end)
local bob = track(TweenService:Create(floatBtn, TweenInfo.new(1.3, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), { Position = UDim2.new(1, -18, 1, -34) }))
bob:Play()

--========================== 15. PUBLIC API ==========================
local MusicAPI = {}
function MusicAPI:AddSong(args) local s, e = Lib.addSong(args); if s then refreshHome() end return s, e end
function MusicAPI:CreatePlaylist(args) local p, e = Lib.createPlaylist(args); if p then refreshHome() end return p, e end
function MusicAPI:AddExistingSong(song, playlistId) return Lib.addExisting(song, playlistId) end -- rejects other creators' songs
function MusicAPI:Play(song) if type(song) == "table" then Player.setQueue({ song }, 1, nil) end end
function MusicAPI:Open() MusicUI.Open() end
function MusicAPI:Close() MusicUI.Close() end
function MusicAPI:Toggle() MusicUI.Toggle() end
Hub.Music = MusicAPI
Hub.Spotify = SpotifyAPI
Hub.Notify = function(_, t, b) notify(t, b) end

local mainTab = Hub:AddTab("Main", "sparkles")
local socialTab = Hub:AddTab("Social", "link-2")
function Hub:AddButton(o) return mainTab:AddButton(o) end
function Hub:AddSocialButton(o)
	assert(type(o) == "table" and type(o.Name) == "string", "AddSocialButton needs { Name = ... }")
	o.Icon = o.Icon or "link-2"
	return socialTab:AddSocialButton(o)
end
function Hub:AddSocialPresets(links)
	local presets = {
		{ Name = "Discord", Icon = "message-circle", IconColor = Color3.fromRGB(114, 137, 255) },
		{ Name = "YouTube", Icon = "youtube", IconColor = Color3.fromRGB(255, 93, 105) },
		{ Name = "TikTok", Icon = "music-2", IconColor = Color3.fromRGB(85, 234, 225) },
	}
	for _, p in ipairs(presets) do
		local url = links and links[p.Name]
		p.SpinDuration = 0.9
		p.Callback = function()
			if not validHttps(url) then notify(p.Name, "Link not set in CONFIG.SOCIAL_LINKS") return end
			if setclipboard then pcall(setclipboard, url); notify(p.Name, "Link copied") else notify(p.Name, url, 6) end
		end
		Hub:AddSocialButton(p)
	end
end
function Hub:Destroy()
	Player.token += 1
	pcall(function() sound:Stop() end)
	Stars.stop(); flushData()
	if genv.__ToxicHub == self then genv.__ToxicHub = nil end
	cleanup()
end

mainTab:AddButton({ Name = "Music Toggle", Description = "Open / close the music player", Icon = "music", Callback = function() MusicUI.Toggle() end })
mainTab:AddButton({ Name = "Reset window", Description = "Back to default size and position", Icon = "settings", Callback = function()
	win.AnchorPoint = Vector2.new(0.5, 0.5); win.Position = UDim2.fromScale(0.5, 0.5)
	win.Size = isMobile and UDim2.fromScale(0.94, 0.86) or UDim2.fromScale(0.58, 0.68)
	responsiveHub()
end })
mainTab:AddButton({ Name = "Destroy hub", Description = "Stop music, delete cached images, disconnect everything", Icon = "x", Callback = function() Hub:Destroy() end })
Hub:AddSocialPresets(CONFIG.SOCIAL_LINKS)

genv.__ToxicHub = Hub
loadData(); loadSpotifySession(); initImageCache(); Lib.allSong(); refreshHome(); showView("home")
task.spawn(Lib.syncDirty)
if not CAP.request then notify("Executor", "request/http_request missing: Supabase + URL songs disabled", 6) end
if not CAP.write then notify("Executor", "writefile family missing: no local cache", 6) end
if CAP.write and not CAP.delete then notify("Executor", "listfiles/delfile missing: cached images are NOT auto-deleted", 6) end
if not SB.enabled() then notify("Supabase", "not configured - running local-only", 5) end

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

return Hub