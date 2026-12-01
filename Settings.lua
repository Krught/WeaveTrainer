-- WeaveTrainer: in-game settings panel with Drill, Rules and Addon tabs.

local ADDON, ns = ...
local Engine = ns.Engine

local S = {}
ns.Settings = S

-- kind: "num" (- / + buttons), "bool" / "choice" (click to cycle) for engine
-- settings; "dbbool" for addon options stored straight in the saved variables.
local TABS = {
	{ id = "drill", label = "Drill", rows = {
		{ key = "mode", label = "Mode", kind = "choice", choices = {
			{ "weave", "Weaving only" },
			{ "rotation", "Full rotation (shots, mana, items)" },
		} },
		{ key = "rotationStyle", label = "Rotation (guide)", kind = "choice", choices = {
			{ "max", "Max weave (Hard)" },
			{ "normal", "Normal weave (Medium, Aimed Shot)" },
		} },
		{ key = "encounter", label = "Encounter", kind = "choice", choices = {
			{ "dummy", "Training dummy" },
			{ "boss", "Boss: moves, knockback, stay-out" },
			{ "moving", "Drifting target (keeps moving)" },
		} },
		{ key = "targetSize", label = "Target size", kind = "choice", choices = {
			{ "boss", "Boss: melee 5, shots from 11.67 yd" },
			{ "player", "Player-sized: melee 5, shots from 11 yd" },
			{ "large", "Large: melee 7, shots from 13.67 yd" },
		} },
		{ key = "backpedal", label = "Walk out by", kind = "bool",
			on = "Backpedalling (4.5 yd/s)", off = "Turning and running" },
		{ key = "turnTime", label = "Time to turn around", kind = "num", step = 0.05, min = 0, max = 1, fmt = "%.2f s" },
		{ key = "sideIn", label = "Turn / strafe keys (sideways)", kind = "choice", choices = {
			{ "left", "Left goes in, right goes out" },
			{ "right", "Left goes out, right goes in" },
		} },
		{ key = "latency", label = "Latency (ms)", kind = "num", step = 10, min = 0, max = 400, fmt = "%d ms" },
		{ key = "usePing", label = "Use my real ping", kind = "dbbool", on = "Yes (overrides latency)", off = "No" },
		{ key = "preMove", label = "Pre-move (latency window)", kind = "bool",
			on = "Move in the last <latency> of the windup", off = "Off: stand still to the end" },
		{ key = "weaponToggle", label = "Melee / Auto Shot toggling", kind = "choice", choices = {
			{ "manual", "Manual: macros / keys (guide)" },
			{ "auto", "Auto-swap: switches with range" },
			{ "always", "Both always on (simplified)" },
		} },
		{ key = "liveWaste", label = "Wasted time while playing", kind = "dbbool",
			on = "Shown", off = "Hidden (end report; free mode: averages)" },
		{ key = "markAlways", label = "Hunter's Mark on the boss", kind = "bool",
			on = "Always on (kept up for you)", off = "You keep it up (it lasts 2 min)" },
	} },
	{ id = "rules", label = "Rules", rows = {
		{ key = "gearSource", label = "Weapons, haste, run speed", kind = "dbchoice", choices = {
			{ "live", "My equipped gear (as it is now)" },
			{ "custom", "The values below" },
		} },
		{ key = "rangedSpeed", label = "Bow / gun speed", kind = "num", step = 0.1, min = 1.5, max = 4, fmt = "%.2f s", gear = true },
		{ key = "rangedHaste", label = "Ranged haste", kind = "num", step = 1, min = 0, max = 50, fmt = "%d%%", gear = true },
		{ key = "meleeSpeed", label = "Two-hander speed", kind = "num", step = 0.1, min = 1.5, max = 4.5, fmt = "%.2f s", gear = true },
		{ key = "runSpeed", label = "Run speed", kind = "num", step = 0.07, min = 5, max = 10, fmt = "%.2f yd/s", gear = true },
		{ key = "meleeResetsRanged", label = "Swing restarts Auto Shot", kind = "bool", on = "Yes (Forever)", off = "No" },
		{ key = "autoSwapDelay", label = "Auto-swap delay (unconfirmed)", kind = "num", step = 0.05, min = 0, max = 0.5, fmt = "%.2f s" },
		{ key = "retryInterval", label = "Held Auto Shot retries", kind = "choice", choices = {
			{ 0.5, "Every 0.5 s (game)" },
			{ 0, "As soon as you stop (sim)" },
		} },
		{ key = "useKick", label = "Strider Kick", kind = "bool", on = "On", off = "Off" },
		{ key = "useMongoose", label = "Mongoose Bite", kind = "bool", on = "On", off = "Off" },
		{ key = "coachMargin", label = "Coach reaction margin", kind = "num", step = 0.05, min = 0, max = 0.6, fmt = "%.2f s" },
	} },
	{ id = "char", label = "Character", rows = {
		{ key = "statsSource", label = "Mana and regen from", kind = "dbchoice", choices = {
			{ "live", "My real character (as it is now)" },
			{ "custom", "Custom stats and buffs (below)" },
		} },
		{ key = "int", label = "Intellect (gear, no buffs)", kind = "cnum", step = 5, min = 0, max = 600, fmt = "%d" },
		{ key = "spirit", label = "Spirit (gear, no buffs)", kind = "cnum", step = 5, min = 0, max = 600, fmt = "%d" },
		{ key = "mp5", label = "MP5 from gear", kind = "cnum", step = 1, min = 0, max = 200, fmt = "%d" },
		-- Buffs: a second column.
		{ key = "ai", label = "Arcane Intellect (+31 Int)", kind = "cbuff", col = 2 },
		{ key = "motw", label = "Mark of the Wild (+16 all)", kind = "cbuff", col = 2 },
		{ key = "songflower", label = "Songflower (+15 all)", kind = "cbuff", col = 2 },
		{ key = "divine", label = "Divine Spirit (+40 Spi)", kind = "cbuff", col = 2 },
		{ key = "zanza", label = "Spirit of Zanza (+50 Spi)", kind = "cbuff", col = 2 },
		{ key = "wisdom", label = "Blessing of Wisdom (+40 MP5)", kind = "cbuff", col = 2 },
		{ key = "manaspring", label = "Mana Spring (+25 MP5)", kind = "cbuff", col = 2 },
		{ key = "mageblood", label = "Mageblood", kind = "cbuff", col = 2, choices = {
			{ false, "None" }, { 1, "Elixir (+12 MP5)" }, { 2, "Greater (+20 MP5)" },
		} },
		{ key = "flask", label = "Distilled Wisdom (+2000)", kind = "cbuff", col = 2 },
	} },
	{ id = "display", label = "Display", rows = {
		{ key = "worldColors", label = "World colours (zones on the ground)", kind = "dbbool",
			on = "Shown", off = "Hidden: judge it yourself" },
		{ key = "distText", label = "Yards readouts in the view", kind = "dbbool", on = "Shown", off = "Hidden" },
		{ key = "rangeLights", label = "Range readout (Appel style)", kind = "dbbool", on = "Shown", off = "Hidden" },
		{ key = "rangeYards", label = "Range readout shows", kind = "dbbool", on = "Yards", off = "Band name" },
		{ key = "dzMeter", label = "Dead-zone meter in the readout", kind = "dbbool", on = "On", off = "Off" },
		{ key = "dzBoxes", label = "Dead-zone meter look", kind = "dbbool", on = "Blocks", off = "Solid bar" },
		{ key = "dzGradient", label = "Dead-zone meter colour", kind = "dbbool", on = "Dead zone to Melee", off = "Dead zone colour" },
		{ key = "swingStyle", label = "Auto Shot bar style", kind = "dbchoice", choices = {
			{ "default", "Fill + Auto Shot line + windup zone" },
			{ "twophase", "Two phases (move / stand still)" },
			{ "twobands", "Two bands meeting at Auto Shot" },
		} },
		{ key = "swingText", label = "Swing timer text", kind = "dbbool", on = "Shown", off = "Hidden" },
		{ key = "ghostMarker", label = "Ghost on the position bar", kind = "dbbool", on = "On", off = "Off" },
		{ key = "recentShow", label = "Last pressed buttons", kind = "dbbool", on = "Shown (above the debuffs)", off = "Hidden" },
		{ key = "combatAnims", label = "Your character", kind = "dbbool",
			on = "Combat animations (swing, shoot, ready)", off = "Walking only" },
	} },
	{ id = "addon", label = "Addon", rows = {
		{ key = "coach", label = "Coach cues", kind = "dbbool", on = "On", off = "Off" },
		{ key = "sound", label = "Sound cues", kind = "dbbool", on = "On", off = "Off" },
		{ key = "flightMaster", label = "Open at a flight master", kind = "dbbool", on = "Yes", off = "No" },
		{ key = "flightStart", label = "Open when a flight starts", kind = "dbbool", on = "Yes", off = "No" },
		{ key = "flightClose", label = "Close when you land", kind = "dbbool", on = "Yes (if it opened itself)", off = "No" },
		{ key = "autoKeys", label = "Find my keybinds on open", kind = "dbbool", on = "Yes (keeps keys you set)", off = "No (Keybinds > Find)" },
		{ key = "live", label = "Live mode (real fights)", kind = "dbbool", on = "On", off = "Off",
			after = function(v) ns.Live.SetEnabled(v) end },
		{ key = "liveShow", label = "Live panel in fights", kind = "dbbool", on = "Show", off = "Hide (chat summary only)" },
		{ key = "share", label = "Share best scores with guild", kind = "dbbool", on = "Yes", off = "No" },
		{ key = "minimapHide", label = "Minimap button", kind = "dbbool", on = "Hidden", off = "Shown",
			after = function(v) ns.db.minimap.hide = v; ns.Extras.UpdateMinimap() end },
	} },
}

local tab = "drill"

local function isDb(row) return row.kind == "dbbool" or row.kind == "dbchoice" end

local function custom()
	local c = ns.db.custom
	if type(c) ~= "table" then c = {}; ns.db.custom = c end
	for k, v in pairs(ns.Stats.CUSTOM_DEFAULTS) do
		if c[k] == nil then
			if type(v) == "table" then c[k] = {}; for kk, vv in pairs(v) do c[k][kk] = vv end else c[k] = v end
		end
	end
	return c
end

local function get(row)
	if isDb(row) then return ns.db[row.key] end
	if row.kind == "cnum" then return custom()[row.key] end
	if row.kind == "cbuff" then return custom().buffs[row.key] or false end
	local v = ns.db.settings[row.key]
	if v == nil then v = Engine.DEFAULTS[row.key] end
	return v
end

local function set(row, v)
	if row.kind == "cnum" then custom()[row.key] = v
	elseif row.kind == "cbuff" then custom().buffs[row.key] = v or nil
	elseif isDb(row) then ns.db[row.key] = v else ns.db.settings[row.key] = v end
	if row.also then ns.db.settings[row.also] = v end
	if row.after then row.after(v) end
end

local function same(a, b)
	if type(a) == "number" and type(b) == "number" then return math.abs(a - b) < 0.001 end
	return a == b
end

local function changed()
	S.Refresh()
	ns.UI:SettingsChanged()
end

function S.Open()
	local UI = ns.UI
	if not S.panel then S.Create(UI) end
	ns.Overlay.HideAll(S)
	if UI.eng.running then UI.eng:SetPaused(true) end
	S.Refresh()
	S.panel:Show()
	UI:RefreshButtons()
end

function S.Close()
	if S.panel then S.panel:Hide() end
	ns.UI:RefreshButtons()
end

function S.Create(UI)
	local p = CreateFrame("Frame", nil, UI.view)
	S.panel = p
	p:SetAllPoints()
	p:SetFrameLevel(UI.view:GetFrameLevel() + 20)
	p:EnableMouse(true)
	local bg = p:CreateTexture(nil, "BACKGROUND")
	bg:SetColorTexture(0, 0, 0, 0.94)
	bg:SetAllPoints()

	local title = p:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", 16, -10)
	title:SetText("Settings")
	S.tabs = {}
	for i, t in ipairs(TABS) do
		local b = UI.button(p, t.label, 58, function() tab = t.id; S.Refresh() end)
		b:SetSize(58, 20)
		b:SetPoint("LEFT", title, "RIGHT", 10 + (i - 1) * 60, 0)
		S.tabs[t.id] = { button = b, label = t.label }
	end

	local done = UI.button(p, "Done", 56, S.Close)
	done:SetPoint("TOPRIGHT", -10, -8)
	local reset = UI.button(p, "Defaults", 70, function()
		local keep = ns.db.settings.duration
		ns.db.settings = { duration = keep }
		changed()
	end)
	reset:SetPoint("RIGHT", done, "LEFT", -4, 0)
	S.charBtn = UI.button(p, "My character", 92, function()
		ns.Stats.Apply()
		changed()
	end)
	S.charBtn:SetPoint("BOTTOMRIGHT", -10, 6)

	S.widgets = {}
	for _, t in ipairs(TABS) do
		S.widgets[t.id] = {}
		local n1, n2 = 0, 0
		for i, row in ipairs(t.rows) do
			local col2 = row.col == 2
			local idx
			if col2 then n2 = n2 + 1; idx = n2 else n1 = n1 + 1; idx = n1 end
			local y = -36 - (idx - 1) * 19
			local lx, wx, bw = 24, 220, 260
			if t.id == "char" then
				-- Two columns: your stats on the left, buffs on the right.
				if col2 then lx, wx, bw = 300, 462, 100 else lx, wx, bw = 16, 150, 128 end
			end
			local w = {}
			w.label = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			w.label:SetPoint("TOPLEFT", lx, y - 4)
			w.label:SetText(row.label)
			if row.kind == "num" or row.kind == "cnum" then
				w.minus = UI.button(p, "-", 24, function()
					set(row, math.max(row.min, math.floor((get(row) - row.step) / row.step + 0.5) * row.step))
					changed()
				end)
				w.minus:SetSize(24, 18)
				w.minus:SetPoint("TOPLEFT", wx, y)
				w.value = p:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
				w.value:SetPoint("LEFT", w.minus, "RIGHT", 6, 0)
				w.value:SetWidth(t.id == "char" and 50 or 80)
				w.plus = UI.button(p, "+", 24, function()
					set(row, math.min(row.max, math.floor((get(row) + row.step) / row.step + 0.5) * row.step))
					changed()
				end)
				w.plus:SetSize(24, 18)
				w.plus:SetPoint("LEFT", w.value, "RIGHT", 6, 0)
			else
				w.button = UI.button(p, "", bw, function()
					if row.choices then
						local cur, idx = get(row), 1
						for j, c in ipairs(row.choices) do
							if same(c[1], cur) then idx = j end
						end
						set(row, row.choices[idx % #row.choices + 1][1])
					else
						set(row, not get(row))
					end
					changed()
				end)
				w.button:SetSize(bw, 18)
				w.button:SetPoint("TOPLEFT", wx, y)
			end
			S.widgets[t.id][i] = w
		end
	end
	S.note = p:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	S.note:SetPoint("BOTTOMLEFT", 24, 6)
	S.note:SetWidth(440)
	S.note:SetJustifyH("LEFT")
	p:Hide()
end

-- What the next drill will use for weapons and run speed.
function S.GearSummary()
	if ns.db.gearSource == "custom" then
		return "Using the values here. 'My character' copies your equipped gear into them."
	end
	local g = ns.Stats.Gear()
	if not g then return "Couldn't read your gear (not a hunter, no ranged weapon, or in combat): using the values here." end
	return ("Your gear: |cffffffffbow/gun %.2f s|r, |cffffffff%d%% ranged haste|r, |cffffffff2H %s|r, |cffffffffrun %s|r. The rest follows WoWSims Forever (SV Weave)."):format(
		g.rangedSpeed, g.rangedHaste or 0, g.meleeSpeed and ("%.2f s"):format(g.meleeSpeed) or "?",
		g.runSpeed and ("%.2f yd/s"):format(g.runSpeed) or "as set")
end

-- What the next drill will use for mana.
function S.CharSummary()
	local m = ns.Stats.Mana()
	if not m or not m.manaMax then
		return "Couldn't read your character (not a hunter, or in combat): the drill uses the Rules defaults."
	end
	local how = ns.db.statsSource == "custom" and "Custom" or "Your character"
	local stats = (m.int and m.spirit) and (" (Int %d, Spi %d)"):format(m.int, m.spirit) or ""
	return ("%s%s: |cffffffff%d mana|r, |cffffffff%.1f MP5|r always, |cffffffff+%.1f/s|r spirit regen after 5 s without spending (in combat rules)."):format(
		how, stats, m.manaMax, m.mp5 or 0, m.spiritRegen or 0)
end

function S.Refresh()
	if not S.panel then return end
	for id, t in pairs(S.tabs) do
		t.button:SetText(id == tab and ("|cffffd100" .. t.label .. "|r") or t.label)
	end
	if tab == "rules" or tab == "char" then S.charBtn:Show() else S.charBtn:Hide() end
	S.note:SetText(tab == "char" and S.CharSummary() or ({
		drill = "Changes apply to the next drill.",
		rules = S.GearSummary(),
		addon = "Live mode grades your weaving in real fights from the combat log.",
		display = "Turn helpers off to practise judging the distance yourself.",
	})[tab])
	for _, t in ipairs(TABS) do
		for i, row in ipairs(t.rows) do
			local w, shown = S.widgets[t.id][i], t.id == tab
			for _, x in pairs(w) do
				if shown then x:Show() else x:Hide() end
			end
			if shown then
				local v = get(row)
				if row.kind == "num" or row.kind == "cnum" then
					w.value:SetText(row.fmt:format(row.fmt:find("%%d") and math.floor(v + 0.5) or v))
				elseif row.choices then
					local label = tostring(v)
					for _, c in ipairs(row.choices) do
						if same(c[1], v) then label = c[2] end
					end
					w.button:SetText(label)
				elseif row.kind == "cbuff" then
					w.button:SetText(v and "|cff40ff40On|r" or "Off")
				else
					w.button:SetText(v and row.on or row.off)
				end
				-- Custom values only matter in custom mode.
				if t.id == "char" and row.key ~= "statsSource" then
					w.label:SetAlpha(ns.db.statsSource ~= "custom" and 0.45 or 1)
				elseif row.gear then
					w.label:SetAlpha(ns.db.gearSource == "custom" and 1 or 0.45)
				end
			end
		end
	end
end
