-- WeaveTrainer: saved variables, events and slash commands.

local ADDON, ns = ...
local Engine = ns.Engine

local DB_DEFAULTS = {
	settings = {},  -- overrides of Engine.DEFAULTS
	best = {},      -- best score per drill length
	coach = true,
	flightMaster = true, -- open when you talk to a flight master
	flightStart = true,  -- open when a flight starts
	flightClose = true,  -- close again when you land (only if it opened itself)
	keys = {},      -- filled from ns.ACTIONS defaults (Keybinds.lua)
	sound = true,
	ghostMarker = true,
	worldColors = true,   -- coloured zones on the ground
	distText = true,      -- yards readouts in the view
	rangeLights = true,   -- range box + dead-zone lights
	rangeYards = false,   -- range box shows yards instead of the band name
	dzMeter = true,       -- Appel's dead-zone meter inside the readout
	dzBoxes = true,       -- blocks (false: one solid bar)
	dzGradient = true,    -- dead zone -> melee colours along the row
	swingStyle = "default",
	swingText = true,
	liveWaste = false,    -- wasted-time line while playing (false: end report only)
	combatAnims = true,
	viewAngle = 0,
	statsSource = "live", -- mana from your real character ("custom": Settings > Character)
	custom = { int = 140, spirit = 90, mp5 = 15, buffs = { ai = true, motw = true, wisdom = true } },        -- camera: 0 behind you, 90 left side, 180 boss side, 270 right side   -- your model swings, shoots and stands ready
	autoKeys = true,      -- find your WoW keybinds when the window opens
	manualKeys = {},      -- actions whose keys you set yourself (finding keys leaves them)
	realBars = true,      -- show the drill on your real action bars
	barsLocked = false,   -- extra bars: drag freely (true: hold Shift)
	gearSource = "live",  -- weapons, haste, run speed from your equipped gear ("custom": Settings > Rules)
	usePing = true,
	live = true,          -- grade weaving in real fights
	liveShow = true,
	share = false,        -- guild score sharing is opt-in
	minimapHide = false,
	minimap = { angle = 200, hide = false },
	history = {},
	guild = {},
	challenges = {},
	bestStreak = 0,
	replays = false,      -- { last = packed recording, best = { weave = ..., rotation = ... } } (Playback.Pack)
	botTourSeen = false,  -- the bot's step-by-step tour has been shown once
	ghostModel = true,    -- replay: see-through model of the other run
	simImport = false,    -- { packed = recording, info = summary } of an imported WoWSims log (SimImport.lua)
	simGhost = false,     -- train against the imported sim instead of the perfect bot
	simLoop = true,       -- the WoWSims run loops when you watch it
	recentShow = true,    -- the fading row of the buttons you pressed last (Recent.lua)
	playFeed = true,      -- playback: steps and "What just happened" in the view
	playSpeed = 1,
}

local function msg(text)
	print("|cffffd100Weave Trainer:|r " .. text)
end
ns.msg = msg

local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("PLAYER_REGEN_DISABLED")
ev:RegisterEvent("PLAYER_REGEN_ENABLED")
-- Flight events; pcall in case this client doesn't know one of them.
for _, e in ipairs({ "TAXIMAP_OPENED", "TAXIMAP_CLOSED", "PLAYER_CONTROL_LOST", "PLAYER_CONTROL_GAINED" }) do
	pcall(ev.RegisterEvent, ev, e)
end

local autoOpened = false -- the trainer opened itself (flight master / flight)

local function onTaxi() return UnitOnTaxi and UnitOnTaxi("player") end

local function autoOpen()
	if InCombatLockdown() then return end
	ns.UI:Create()
	if not ns.UI.frame:IsShown() then
		ns.UI.frame:Show()
		autoOpened = true
	end
end

local function autoClose()
	local UI = ns.UI
	if autoOpened and ns.db.flightClose and UI.frame and UI.frame:IsShown()
		and not (UI.eng.running and not UI.eng.paused) then
		UI.frame:Hide()
	end
	autoOpened = false
end

local function later(secs, fn)
	if C_Timer and C_Timer.After then C_Timer.After(secs, fn) else fn() end
end
ev:SetScript("OnEvent", function(_, event, arg1)
	if event == "ADDON_LOADED" and arg1 == ADDON then
		WeaveTrainerDB = WeaveTrainerDB or {}
		local db = WeaveTrainerDB
		for k, v in pairs(DB_DEFAULTS) do
			if db[k] == nil then
				if type(v) == "table" then
					local copy = {}
					for kk, vv in pairs(v) do copy[kk] = vv end
					db[k] = copy
				else
					db[k] = v
				end
			end
		end
		ns.db = db
		if type(db.replays) ~= "table" then db.replays = {} end
		if type(db.replays.best) ~= "table" then db.replays.best = {} end
		-- The old "melee macro / Auto Shot keys: automatic" rule is now a weapon-toggling choice.
		if db.settings.needStartAttack == false and db.settings.weaponToggle == nil then
			db.settings.weaponToggle = "always"
		end
		db.settings.needStartAttack, db.settings.needAutoShot = nil, nil
		ns.Keybinds.FillDefaults(db.keys)
		ns.Macros.Init(db)
	elseif event == "PLAYER_LOGIN" then
		ns.Extras.InitComm()
		ns.Extras.CreateMinimapButton()
		ns.Live.Init()
	elseif event == "PLAYER_REGEN_DISABLED" then
		ns.UI:OnCombat(true)
	elseif event == "PLAYER_REGEN_ENABLED" then
		ns.UI:OnCombat(false)
	elseif not ns.db then
		return
	elseif event == "TAXIMAP_OPENED" then
		if ns.db.flightMaster then autoOpen() end
	elseif event == "TAXIMAP_CLOSED" then
		-- Walked away without flying: close again.
		later(1, function() if not onTaxi() then autoClose() end end)
	elseif event == "PLAYER_CONTROL_LOST" then
		-- The taxi flag is set a moment after control is lost.
		later(0.5, function()
			if onTaxi() and ns.db.flightStart then autoOpen() end
		end)
	elseif event == "PLAYER_CONTROL_GAINED" then
		later(0.5, function() if not onTaxi() then autoClose() end end)
	end
end)

local function settingValue(name)
	local v = ns.db.settings[name]
	if v == nil then v = Engine.DEFAULTS[name] end
	return v
end

local function listSettings()
	local names = {}
	for k in pairs(Engine.DEFAULTS) do names[#names + 1] = k end
	table.sort(names)
	for _, k in ipairs(names) do
		local v = settingValue(k)
		local changed = ns.db.settings[k] ~= nil and ns.db.settings[k] ~= Engine.DEFAULTS[k]
		msg(("  %s = %s%s"):format(k, tostring(v), changed and " |cff40ff40(changed)|r" or ""))
	end
end

local HELP = {
	"/weave - open or close the trainer",
	"/weave set <name> <value> - change a rule, e.g. /weave set rangedSpeed 2.8",
	"/weave rules - list all rules and their values",
	"/weave defaults - reset all rules",
	"/weave keys - open the keybind panel",
	"/weave macros - open the macro editor",
	"/weave tutorial | challenges | history | replay | settings",
	"/weave watch - watch the perfect player (bot) play your current drill",
	"/weave import - paste a WoWSims log to watch it and train against it (or the WoWSims button)",
	"/weave char - copy your equipped gear into the custom values (Settings > Rules)",
	"/weave view [0|90|180|270|custom] - camera: behind you, left side, boss side, right side, custom orbit (or V)",
	"/weave findkeys [all] - find your WoW keybinds for every ability (all: replace keys you set too)",
	"/weave model - what your character model can show (if weapons don't appear in hand)",
	"/weave live on|off - grade weaving in real fights",
	"/weave scale <0.5-2> - window size (or drag the corner grip)",
	"/weave resetpos - reset the window's position and size",
}

SLASH_WEAVETRAINER1 = "/weave"
SLASH_WEAVETRAINER2 = "/wt"
SlashCmdList.WEAVETRAINER = function(input)
	local cmd, a, b = strsplit(" ", strtrim(input or ""), 3)
	cmd = (cmd or ""):lower()

	if cmd == "" then
		ns.UI:Toggle_Window()

	elseif cmd == "set" and a and b then
		-- Match the setting name case-insensitively.
		local name
		for k in pairs(Engine.DEFAULTS) do
			if k:lower() == a:lower() then name = k end
		end
		if not name then return msg("unknown rule '" .. a .. "'. /weave rules lists them.") end
		local def = Engine.DEFAULTS[name]
		local value
		if type(def) == "boolean" then
			local l = b:lower()
			if l == "on" or l == "true" or l == "1" then value = true
			elseif l == "off" or l == "false" or l == "0" then value = false end
		else
			value = tonumber(b)
			if value and value < 0 then value = nil end
		end
		if value == nil then return msg("bad value '" .. b .. "' for " .. name) end
		ns.db.settings[name] = value
		msg(("%s = %s"):format(name, tostring(value)))
		ns.UI:SettingsChanged()

	elseif cmd == "rules" then
		listSettings()

	elseif cmd == "defaults" then
		ns.db.settings = {}
		msg("all rules reset to defaults.")
		ns.UI:SettingsChanged()

	elseif cmd == "tutorial" or cmd == "challenges" or cmd == "history" or cmd == "replay" or cmd == "settings" then
		ns.UI:Create()
		ns.UI.frame:Show()
		if cmd == "tutorial" then ns.Tutorial.Start()
		elseif cmd == "challenges" then ns.Challenges.Open()
		elseif cmd == "history" then ns.History.Open()
		elseif cmd == "replay" then ns.Replay.Open()
		else ns.Settings.Open() end

	elseif cmd == "import" or cmd == "sim" then
		ns.UI:Create()
		ns.UI.frame:Show()
		ns.Sim.Open()

	elseif cmd == "watch" or cmd == "bot" then
		ns.UI:Create()
		ns.Player.StartBot()

	elseif cmd == "findkeys" then
		ns.UI:Create()
		ns.Keybinds.ImportGame(a == "all")
	elseif cmd == "view" then
		ns.UI:Create()
		local ang = tonumber(a)
		if a == "custom" then ns.UI:SetView("custom")
		elseif ang and ang % 90 == 0 then ns.UI:SetView(ang % 360) else ns.UI:SetView() end
		ns.msg("view: " .. ns.UI.VIEW_NAMES[ns.db.viewAngle or 0])
	elseif cmd == "model" then
		ns.UI:Create()
		ns.UI:ModelReport()
	elseif cmd == "char" then
		ns.Stats.Apply()

	elseif cmd == "live" then
		ns.db.live = (a or ""):lower() ~= "off"
		ns.Live.SetEnabled(ns.db.live)
		msg("live mode " .. (ns.db.live and "on" or "off") .. ".")

	elseif cmd == "macros" or cmd == "macro" then
		ns.UI:Create()
		ns.UI.frame:Show()
		ns.Macros.Open()

	elseif cmd == "keys" or cmd == "bind" then
		ns.UI:Create()
		ns.UI.frame:Show()
		ns.Keybinds.Open()

	elseif cmd == "resetpos" then
		ns.db.pos, ns.db.scale = nil, nil
		if ns.UI.frame then
			ns.UI.frame:SetScale(1)
			ns.UI.frame:ClearAllPoints()
			ns.UI.frame:SetPoint("CENTER")
		end

	elseif cmd == "scale" then
		local n = tonumber(a)
		if not n then return msg("usage: /weave scale 0.5 - 2 (now " .. (ns.db.scale or 1) .. ")") end
		ns.UI:Create()
		ns.UI:SetWindowScale(n)
		msg(("window scale %.2f"):format(ns.UI.frame:GetScale()))

	else
		for _, line in ipairs(HELP) do msg(line) end
	end
end
