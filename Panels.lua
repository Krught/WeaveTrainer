-- WeaveTrainer: History (with guild), Challenges and Replay panels.
-- Each is an overlay on the view, like Keybinds / Settings / Macros.

local ADDON, ns = ...

local max, min, floor = math.max, math.min, math.floor

-- Shared overlay plumbing ------------------------------------------------

local Overlay = {}
ns.Overlay = Overlay
Overlay.all = {}

function Overlay.New(mod, title)
	local UI = ns.UI
	local p = CreateFrame("Frame", nil, UI.view)
	mod.panel = p
	p:SetAllPoints()
	p:SetFrameLevel(UI.view:GetFrameLevel() + 20)
	p:EnableMouse(true)
	local bg = p:CreateTexture(nil, "BACKGROUND")
	bg:SetColorTexture(0, 0, 0, 0.94)
	bg:SetAllPoints()
	local t = p:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	t:SetPoint("TOPLEFT", 16, -10)
	t:SetText(title)
	p.title = t
	local done = UI.button(p, "Done", 60, function() Overlay.Close(mod) end)
	done:SetPoint("TOPRIGHT", -10, -8)
	p:Hide()
	Overlay.all[#Overlay.all + 1] = mod
	return p
end

-- Hide every overlay (theirs and ours) and the results screen.
function Overlay.HideAll(except)
	local UI = ns.UI
	if UI.results then UI.results:Hide() end
	for _, m in ipairs({ ns.Keybinds, ns.Settings, ns.Macros }) do
		if m ~= except and m.panel and m.panel:IsShown() then
			if m.Close then m.Close() else m.panel:Hide() end
		end
	end
	for _, m in ipairs(Overlay.all) do
		if m ~= except and m.panel then m.panel:Hide() end
	end
end

function Overlay.Open(mod)
	local UI = ns.UI
	if not mod.panel then mod.Create() end
	Overlay.HideAll(mod)
	if UI.eng.running then UI.eng:SetPaused(true) end
	mod.panel:Show()
	if mod.Refresh then mod.Refresh() end
	UI:RefreshButtons()
end

function Overlay.Close(mod)
	if mod.panel then mod.panel:Hide() end
	ns.UI:RefreshButtons()
end

function Overlay.AnyShown()
	for _, m in ipairs(Overlay.all) do
		if m.panel and m.panel:IsShown() then return m end
	end
end

local function grey(s) return "|cff999999" .. s .. "|r" end
local GRADE_COLOR = { S = "|cffff8000", A = "|cffa335ee", B = "|cff0070dd", C = "|cff1eff00", D = "|cff9d9d9d" }
local function gradeText(g) return (GRADE_COLOR[g] or "") .. (g or "?") .. "|r" end

------------------------------------------------------------------------
-- History: your last runs as bars, plus guildmates' bests

local History = {}
ns.History = History
local histTab = "me"

function History.Open() Overlay.Open(History) end

function History.Create()
	local UI = ns.UI
	local p = Overlay.New(History, "History")
	History.tabs = {}
	for i, t in ipairs({ { "me", "My runs" }, { "guild", "Guild" } }) do
		local b = UI.button(p, t[2], 76, function() histTab = t[1]; History.Refresh() end)
		b:SetSize(76, 20)
		b:SetPoint("LEFT", p.title, "RIGHT", 12 + (i - 1) * 80, 0)
		History.tabs[t[1]] = b
	end
	-- Bar chart of the last 30 scores.
	local chart = CreateFrame("Frame", nil, p)
	History.chart = chart
	chart:SetSize(540, 110)
	chart:SetPoint("TOPLEFT", 18, -40)
	local cbg = chart:CreateTexture(nil, "BACKGROUND")
	cbg:SetColorTexture(1, 1, 1, 0.05)
	cbg:SetAllPoints()
	History.bars = {}
	for i = 1, 30 do
		local b = chart:CreateTexture(nil, "ARTWORK")
		b:SetColorTexture(0.3, 0.6, 1, 0.8)
		b:SetWidth(14)
		b:SetPoint("BOTTOMLEFT", (i - 1) * 18 + 2, 0)
		History.bars[i] = b
	end
	for _, lvl in ipairs({ 50, 70, 85, 95 }) do
		local line = chart:CreateTexture(nil, "BORDER")
		line:SetColorTexture(1, 1, 1, 0.12)
		line:SetHeight(1)
		line:SetPoint("BOTTOMLEFT", 0, 110 * lvl / 100)
		line:SetPoint("BOTTOMRIGHT", 0, 110 * lvl / 100)
	end
	History.text = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	History.text:SetPoint("TOPLEFT", chart, "BOTTOMLEFT", 0, -6)
	History.text:SetWidth(540)
	History.text:SetJustifyH("LEFT")
	History.text:SetSpacing(2)
	History.guildText = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	History.guildText:SetPoint("TOPLEFT", 18, -40)
	History.guildText:SetWidth(540)
	History.guildText:SetJustifyH("LEFT")
	History.guildText:SetSpacing(2)
	History.ask = UI.button(p, "Ask guild", 80, function() ns.Extras.AskGuild() end)
	History.ask:SetSize(80, 20)
	History.ask:SetPoint("RIGHT", p.title, "RIGHT", 330, 0)
end

function History.Refresh()
	if not History.panel or not History.panel:IsShown() then return end
	for k, b in pairs(History.tabs) do
		b:SetText(k == histTab and ("|cffffd100" .. (k == "me" and "My runs" or "Guild") .. "|r") or (k == "me" and "My runs" or "Guild"))
	end
	local mine = histTab == "me"
	if mine then History.chart:Show(); History.text:Show(); History.guildText:Hide(); History.ask:Hide()
	else History.chart:Hide(); History.text:Hide(); History.guildText:Show(); History.ask:Show() end

	if mine then
		local h = ns.db.history
		local first = max(1, #h - 29)
		for i = 1, 30 do
			local r = h[first + i - 1]
			local b = History.bars[i]
			if r then
				b:SetHeight(max(1, 110 * (r.score or 0) / 100))
				if r.mode == "live" then b:SetColorTexture(0.3, 1, 0.4, 0.8)
				elseif r.mode == "rotation" then b:SetColorTexture(1, 0.75, 0.2, 0.8)
				else b:SetColorTexture(0.3, 0.6, 1, 0.8) end
				b:Show()
			else b:Hide() end
		end
		local lines = { grey("Last 30 runs (blue = weave drill, gold = rotation drill, green = live fight). Lines at 50 / 70 / 85 / 95.") }
		for i = #h, max(1, #h - 4), -1 do
			local r = h[i]
			lines[#lines + 1] = ("%s %s  %s %ds  %d weaves, %.2fs per weave%s"):format(
				date and date("%m/%d %H:%M", r.t) or "", gradeText(r.grade), r.mode or "weave", r.dur or 0,
				r.weaves or 0, r.per or 0, r.streak and ("  streak " .. r.streak) or "")
		end
		lines[#lines + 1] = ("Best clean-weave streak: %d"):format(ns.db.bestStreak or 0)
		History.text:SetText(table.concat(lines, "\n"))
	else
		local lines = {}
		if not ns.db.share then
			lines[#lines + 1] = "|cffffd100Guild sharing is off.|r Turn it on under Settings > Addon to send your best scores to"
			lines[#lines + 1] = "guildmates who run Weave Trainer and see theirs here."
		end
		local rows = {}
		for name, bests in pairs(ns.db.guild) do
			for key, b in pairs(bests) do rows[#rows + 1] = { name = name, key = key, b = b } end
		end
		table.sort(rows, function(a, b) if a.key ~= b.key then return a.key < b.key end return a.b.score > b.b.score end)
		for _, r in ipairs(rows) do
			if #lines > 14 then break end
			lines[#lines + 1] = ("%-14s %-16s %s  score %d  %.2fs wasted"):format(r.name, r.key, gradeText(r.b.grade), r.b.score, r.b.waste or 0)
		end
		if #rows == 0 then lines[#lines + 1] = grey("No guild scores yet. Click 'Ask guild'.") end
		local my = {}
		for key, b in pairs(ns.db.best) do my[#my + 1] = ("%s %s %d"):format(tostring(key), gradeText(b.grade), b.score) end
		lines[#lines + 1] = ""
		lines[#lines + 1] = "Your bests: " .. (#my > 0 and table.concat(my, "   ") or grey("none yet"))
		History.guildText:SetText(table.concat(lines, "\n"))
	end
end

------------------------------------------------------------------------
-- Challenges

local Challenges = {}
ns.Challenges = Challenges

-- setup: setting overrides for the drill; check(sm): passed?
Challenges.LIST = {
	{ id = "streak10", name = "Ten in a row", desc = "10 clean weaves in a row.",
		setup = { duration = 120 }, check = function(sm) return (sm.bestStreak or 0) >= 10 end },
	{ id = "tidy", name = "Tidy minute", desc = "60 s, at most 0.25 s wasted per weave, at least 10 weaves.",
		setup = { duration = 60 }, check = function(sm) return sm.weaves >= 10 and sm.wastePerWeave <= 0.25 end },
	{ id = "neverlate", name = "Never late", desc = "2 minutes with under 0.5 s of Auto Shot delay in total, 20+ weaves.",
		setup = { duration = 120 }, check = function(sm) return sm.weaves >= 20 and sm.clip < 0.5 end },
	{ id = "nofaceturn", name = "Backpedal", desc = "60 s walking out by backpedalling, grade B or better.",
		setup = { duration = 60, backpedal = true }, check = function(sm) return sm.score >= 70 end },
	{ id = "bigboss", name = "Big target", desc = "60 s vs a large boss (melee 7 yd, shots from 13.67 yd), grade A.",
		setup = { duration = 60, targetSize = "large" }, check = function(sm) return sm.score >= 85 end },
	{ id = "boss", name = "Boss fight", desc = "3 min boss: it moves, knocks you back and has stay-out windows. B or better, no mechanic hits.",
		setup = { duration = 180, encounter = "boss" }, check = function(sm) return sm.score >= 70 and (sm.mechHits or 0) == 0 end },
	{ id = "rotation", name = "Full rotation", desc = "3 min full rotation: rotation score 90+, under 1 s out of mana.",
		setup = { duration = 180, mode = "rotation" }, check = function(sm) return (sm.rotationScore or 0) >= 90 and (sm.oom or 0) < 1 end },
	{ id = "boom", name = "Boom", desc = "3 min rotation: use a Goblin Sapper Charge and a mana consumable, grade B or better.",
		setup = { duration = 180, mode = "rotation" },
		check = function(sm) return sm.score >= 70 and (sm.used or {}).sapper and ((sm.used or {}).manapot or (sm.used or {}).rune) end },
}

function Challenges.Open() Overlay.Open(Challenges) end

function Challenges.Create()
	local UI = ns.UI
	local p = Overlay.New(Challenges, "Challenges")
	Challenges.rows = {}
	for i, c in ipairs(Challenges.LIST) do
		local y = -38 - (i - 1) * 25
		local b = UI.button(p, "Try", 44, function() Challenges.Start(c) end)
		b:SetSize(44, 20)
		b:SetPoint("TOPLEFT", 14, y)
		local name = p:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		name:SetPoint("LEFT", b, "RIGHT", 8, 0)
		name:SetWidth(110)
		name:SetJustifyH("LEFT")
		local desc = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		desc:SetPoint("LEFT", name, "RIGHT", 6, 0)
		desc:SetWidth(380)
		desc:SetJustifyH("LEFT")
		desc:SetText(c.desc)
		Challenges.rows[i] = { name = name, desc = desc }
	end
end

function Challenges.Refresh()
	for i, c in ipairs(Challenges.LIST) do
		local done = ns.db.challenges[c.id]
		Challenges.rows[i].name:SetText((done and "|cff40ff40[x]|r " or "|cff777777[ ]|r ") .. c.name)
	end
end

function Challenges.Start(c)
	local UI = ns.UI
	Overlay.Close(Challenges)
	ns.Tutorial.Stop()
	UI:NewEngine(c.setup)
	UI.challenge = c
	UI:StartDrill()
	UI:RefreshButtons()
end

-- Called by the UI when a drill finishes. Returns a line for the results screen.
function Challenges.Finish(sm)
	local UI = ns.UI
	local c = UI.challenge
	UI.challenge = nil
	if not c then return nil end
	if c.check(sm) then
		local first = not ns.db.challenges[c.id]
		ns.db.challenges[c.id] = true
		return ("|cff40ff40Challenge complete: %s%s|r"):format(c.name, first and " (new!)" or "")
	end
	return ("|cffff8040Challenge failed: %s|r - %s"):format(c.name, c.desc)
end

------------------------------------------------------------------------
-- Replay: pick a recording to play back in the window (Player.lua): the
-- drill you just finished, and the last run and your best per mode, kept
-- across sessions.

local Replay = {}
ns.Replay = Replay

-- What there is to watch: { title, label, rec | packed, ghost }. The drill
-- you just finished is also the saved "last run": one entry, with its ghost.
local function choices()
	local UI, R = ns.UI, ns.db.replays or {}
	local list = {}
	if UI.lastRec then
		list[1] = { title = "The drill you just finished", label = UI.lastLabel, rec = UI.lastRec, ghost = UI.lastGhost, packed = UI.lastSaved }
	end
	local function add(packed, title, note)
		if not packed then return end
		for _, c in ipairs(list) do
			if c.packed == packed then c.title = c.title .. " " .. note; return end
		end
		list[#list + 1] = { title = title, packed = packed }
	end
	add(R.last, "Your last run", "")
	add(R.best and R.best.weave, "Your best weaving run", "(your best weaving)")
	add(R.best and R.best.rotation, "Your best rotation run", "(your best rotation)")
	if ns.Sim.Rec() then
		list[#list + 1] = { title = "WoWSims run (imported)", packed = ns.db.simImport.packed, sim = true }
	end
	return list
end

local function play(c)
	if c.sim then Overlay.Close(Replay); ns.Sim.Watch(); return end
	local rec, label = c.rec, c.label
	if not rec and c.packed then
		rec = ns.Playback.Unpack(c.packed)
		label = c.packed.meta and c.packed.meta.label
		if not rec then ns.msg("that replay can't be read (saved by an older version)."); return end
	end
	Overlay.Close(Replay)
	ns.Player.StartReplay(rec, ns.Sim.ReplayGhost(c.ghost), { label = label })
end

-- Always the list: it has History too.
function Replay.Open()
	Overlay.Open(Replay)
end

function Replay.Create()
	local p = Overlay.New(Replay, "Replay")
	Replay.rows = {}
	local hist = ns.UI.button(p, "History", 80, function() ns.History.Open() end)
	hist:SetPoint("TOPRIGHT", -76, -8)
	Replay.empty = p:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	Replay.empty:SetPoint("TOPLEFT", 18, -50)
	Replay.empty:SetText("Nothing to replay yet: finish a drill, or import a WoWSims log (WoWSims button).")
	for i = 1, 5 do
		local row = {}
		row.btn = ns.UI.button(p, "Watch", 70, nil)
		row.btn:SetPoint("TOPLEFT", 18, -42 - (i - 1) * 40)
		row.title = p:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		row.title:SetPoint("TOPLEFT", row.btn, "TOPRIGHT", 10, 2)
		row.info = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		row.info:SetPoint("TOPLEFT", row.title, "BOTTOMLEFT", 0, -3)
		Replay.rows[i] = row
	end
	Replay.note = p:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	Replay.note:SetPoint("BOTTOMLEFT", 18, 12)
	Replay.note:SetWidth(540)
	Replay.note:SetJustifyH("LEFT")
	Replay.note:SetText("Your last run and your best run in each mode are kept between sessions. In a replay: Next / Prev jump between your mistakes, View switches to the ghost's run (the perfect bot, or the WoWSims run if you train against it), and the strip under the view jumps anywhere.")
end

function Replay.Refresh()
	local list = choices()
	Replay.empty:SetShown(#list == 0)
	for i, row in ipairs(Replay.rows) do
		local c = list[i]
		if c then
			local meta = c.packed and c.packed.meta or {}
			row.title:SetText(c.title)
			row.info:SetText(grey((c.label or meta.label or "") .. (meta.date and meta.date ~= "" and ("   " .. meta.date) or "")))
			row.btn:SetScript("OnClick", function() play(c) end)
			row.btn:Show(); row.title:Show(); row.info:Show()
		else
			row.btn:Hide(); row.title:Hide(); row.info:Hide()
		end
	end
end

------------------------------------------------------------------------
-- WoWSims import: paste a sim's exported log (SimImport.lua turns it into a
-- recording). Watch it like a replay, train against it as the ghost (the
-- position bar, "Sim:" next press, replays) and compare your drills with it.

local Sim = {}
ns.Sim = Sim

local cache -- { packed = ..., rec = ... }: the unpacked import

-- The imported recording, or nil.
function Sim.Rec()
	local imp = ns.db.simImport
	if type(imp) ~= "table" or not imp.packed then return nil end
	if not cache or cache.packed ~= imp.packed then
		local rec = ns.Playback.Unpack(imp.packed)
		if rec then rec.meta = rec.meta or {}; rec.meta.sim = true end
		cache = { packed = imp.packed, rec = rec }
	end
	return cache.rec
end

function Sim.Info()
	local imp = ns.db.simImport
	return type(imp) == "table" and imp.info or nil
end

-- The sim's recording when it's the ghost to train against.
function Sim.GhostRec()
	return ns.db.simGhost and Sim.Rec() or nil
end

function Sim.IsSim(rec) return rec and rec.meta and rec.meta.sim and true or false end

local function fmtDur(t) return ("%d:%02d"):format(floor((t or 0) / 60), floor((t or 0) % 60)) end

-- A spell or item the trainer has no button for (Blood Fury, trinkets...).
local function otherName(o)
	local name
	if o.kind == "Spell" and GetSpellInfo then name = GetSpellInfo(o.id)
	elseif o.kind == "Item" then
		if C_Item and C_Item.GetItemNameByID then name = C_Item.GetItemNameByID(o.id) end
		if not name and GetItemInfo then name = GetItemInfo(o.id) end
	end
	return name or (o.kind:lower() .. " " .. o.id)
end

local function abilityName(id)
	local a = ns.Data.abilities[id]
	return a and a.name or tostring(id)
end
Sim.AbilityName = abilityName

-- Import pasted text. Returns true, or false and why.
function Sim.Import(text)
	local ok, rec, info = pcall(ns.SimImport.Parse, text, ns.UI:DrillSettings())
	if not ok then return false, "Couldn't read that log: " .. tostring(rec) end
	if not rec then return false, info end
	local style = info.rotationStyle == "normal" and "Normal weave" or "Max weave"
	local label = ("WoWSims %s %s"):format(style, fmtDur(info.duration))
	local okp, packed = pcall(ns.Playback.Pack, rec, {
		date = date and date("%Y-%m-%d %H:%M") or "", label = label, mode = "rotation", sim = true,
	})
	if not okp then return false, "Couldn't save the import: " .. tostring(packed) end
	ns.db.simImport = { packed = packed, info = info }
	cache = nil
	return true
end

function Sim.Clear()
	ns.db.simImport = false
	ns.db.simGhost = false
	cache = nil
end

-- Watch the sim's run in the window, with the coach explaining it.
function Sim.Watch(seek)
	local rec = Sim.Rec()
	if not rec then ns.msg("no WoWSims log imported yet (the WoWSims button).") return end
	Overlay.HideAll()
	local meta = ns.db.simImport.packed.meta or {}
	ns.Player.StartReplay(rec, nil, { label = meta.label, seek = seek, coach = true })
end

-- The ghost for a replay of one of your drills: the sim when you train
-- against it, else the drill's own perfect ghost.
function Sim.ReplayGhost(ghost)
	return Sim.GhostRec() or ghost
end

-- Your drill against the sim, as lines (empty if there's nothing to compare).
function Sim.CompareLines(rec)
	local simRec = Sim.Rec()
	if not (rec and simRec) or Sim.IsSim(rec) then return {} end
	local you, sim = ns.SimImport.Metrics(rec), ns.SimImport.Metrics(simRec)
	return ns.SimImport.Compare(you, sim, abilityName)
end

-- One line for the results screen.
function Sim.ResultLine(rec)
	local simRec = Sim.Rec()
	if not (rec and simRec) then return nil end
	local you, sim = ns.SimImport.Metrics(rec), ns.SimImport.Metrics(simRec)
	if not (you and sim) then return nil end
	local function pair(label, a, b, fmt)
		if not (a and b) then return nil end
		return ("%s " .. fmt .. " |cff999999(" .. fmt .. ")|r"):format(label, a, b)
	end
	local kept = {}
	local function add(x) if x then kept[#kept + 1] = x end end
	add(pair("Auto Shots/min", you.perMin(you.shots), sim.perMin(sim.shots), "%.1f"))
	add(pair("walk-in", you.inDelay, sim.inDelay, "%.2fs"))
	if you.rotation then add(pair("GCD used", you.gcdUse * 100, sim.gcdUse * 100, "%.0f%%")) end
	return "|cff88ccffvs WoWSims:|r " .. table.concat(kept, "   ")
end

function Sim.Open()
	Sim.message = nil
	Overlay.Open(Sim)
end

function Sim.Create()
	local UI = ns.UI
	local p = Overlay.New(Sim, "WoWSims import")
	local help = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	help:SetPoint("TOPLEFT", 18, -38)
	help:SetWidth(540)
	help:SetJustifyH("LEFT")
	help:SetText("In WoWSims Forever, run the sim and use |cffffd100Export log|r on the result. Open the file, select all, copy, then click the box below and paste (Ctrl+V). Pasting a long log can take a second or two.")

	local box = CreateFrame("EditBox", nil, p)
	Sim.box = box
	box:SetSize(540, 40)
	box:SetPoint("TOPLEFT", help, "BOTTOMLEFT", 0, -6)
	box:SetAutoFocus(false)
	box:SetMultiLine(true)
	-- WoW pastes one character at a time and re-wraps the whole box after each one, so a
	-- 600 KB log in an unlimited box takes hours. The box keeps only a little text; the
	-- paste is collected character by character in OnChar (still called past the limit).
	box:SetMaxBytes(1024)
	box:SetFontObject(GameFontHighlightSmall)
	box:SetTextInsets(6, 6, 4, 4)
	local bbg = box:CreateTexture(nil, "BACKGROUND")
	bbg:SetColorTexture(0.12, 0.12, 0.14, 1)
	bbg:SetAllPoints()
	local hint = box:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	hint:SetPoint("LEFT", 8, 0)
	hint:SetText("Click here and paste the exported log (Ctrl+V)")
	Sim.hint = hint
	box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
	local buf, n = {}, 0
	-- Everything pasted or typed since the box was clicked, then empty it again.
	function Sim.TakePaste()
		local text = n > 0 and table.concat(buf, "", 1, n) or ""
		local shown = box:GetText()
		if #shown > #text then text = shown end -- OnChar missed it: use what the box holds
		wipe(buf); n = 0
		box:SetText("")
		return text
	end
	function Sim.PasteSize() return math.max(n, #box:GetText()) end
	box:SetScript("OnEditFocusGained", function(self)
		hint:Hide()
		wipe(buf); n = 0
		self:SetText("")
	end)
	box:SetScript("OnEditFocusLost", function(self) hint:SetShown(Sim.PasteSize() == 0) end)
	box:SetScript("OnChar", function(_, c)
		n = n + 1
		buf[n] = c
		Sim.pasteAt = GetTime()
	end)
	box:SetScript("OnTextChanged", function(_, user)
		if user then Sim.pasteAt = GetTime() end
	end)
	-- A paste arrives in one go: import it once characters stop coming.
	p:SetScript("OnUpdate", function()
		if Sim.pasteAt and GetTime() - Sim.pasteAt > 0.2 then
			Sim.pasteAt = nil
			if Sim.PasteSize() <= 2000 then return end
			Sim.pasted = Sim.TakePaste()
			box:ClearFocus()
			Sim.message = ("Received %d KB, reading the log..."):format(math.ceil(#Sim.pasted / 1024))
			Sim.Refresh()
			-- Let the message draw before the parse takes its moment.
			if C_Timer and C_Timer.After then C_Timer.After(0.05, Sim.DoImport) else Sim.DoImport() end
		end
	end)

	Sim.status = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	Sim.status:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 0, -8)
	Sim.status:SetWidth(262)
	Sim.status:SetJustifyH("LEFT")
	Sim.status:SetJustifyV("TOP")
	Sim.status:SetSpacing(2)

	Sim.compare = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	Sim.compare:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 278, -8)
	Sim.compare:SetWidth(262)
	Sim.compare:SetJustifyH("LEFT")
	Sim.compare:SetJustifyV("TOP")
	Sim.compare:SetSpacing(1)

	local imp = UI.button(p, "Import", 70, function() Sim.DoImport() end)
	imp:SetPoint("BOTTOMLEFT", 18, 10)
	Sim.watchBtn = UI.button(p, "Watch the sim", 104, function() Sim.Watch() end)
	Sim.watchBtn:SetPoint("LEFT", imp, "RIGHT", 6, 0)
	Sim.ghostBtn = UI.button(p, "", 150, function()
		ns.db.simGhost = not ns.db.simGhost
		Sim.Refresh()
	end)
	Sim.ghostBtn:SetPoint("LEFT", Sim.watchBtn, "RIGHT", 6, 0)
	Sim.ghostBtn:SetScript("OnEnter", function(self)
		if not GameTooltip then return end
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText("Train against")
		GameTooltip:AddLine("Sim: the imported run is the ghost on the position bar while you play, its next press shows as \"Sim:\" under the coach, and replays of your drills compare you with it. Bot: the trainer's own perfect player on your drill.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	Sim.ghostBtn:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
	Sim.clearBtn = UI.button(p, "Clear", 60, function() Sim.Clear(); Sim.Refresh() end)
	Sim.clearBtn:SetPoint("LEFT", Sim.ghostBtn, "RIGHT", 6, 0)
end

function Sim.DoImport()
	local text = Sim.pasted or Sim.TakePaste()
	Sim.pasted = nil
	if #text < 50 then Sim.message = "|cffff8040Paste the log into the box first.|r"; Sim.Refresh(); return end
	local ok, why = Sim.Import(text)
	Sim.box:ClearFocus()
	if ok then
		ns.db.simGhost = true
		Sim.message = "|cff40ff40Imported.|r You now train against it (the button below switches back to the bot)."
	else
		Sim.message = "|cffff8040" .. tostring(why) .. "|r"
	end
	Sim.Refresh()
end

function Sim.Refresh()
	if not Sim.panel then return end
	local info, rec = Sim.Info(), Sim.Rec()
	local lines = {}
	if Sim.message then lines[#lines + 1] = Sim.message end
	if info and rec then
		local meta = ns.db.simImport.packed.meta or {}
		lines[#lines + 1] = ("|cffffd100%s|r  %s"):format(meta.label or "WoWSims run", grey(meta.date or ""))
		lines[#lines + 1] = ("%d Auto Shots, %d swings (%d weaves)"):format(info.shots or 0, info.swings or 0, info.weaves or 0)
		lines[#lines + 1] = ("Bow %.2fs +%d%% haste, two-hander %.2fs, %d mana"):format(
			info.rangedSpeed or 0, info.rangedHaste or 0, info.meleeSpeed or 0, info.manaMax or 0)
		if info.avgInDelay then lines[#lines + 1] = ("Walks in %.2fs after the shot on average"):format(info.avgInDelay) end
		local used = {}
		for id, n in pairs(info.used or {}) do used[#used + 1] = { id, n } end
		table.sort(used, function(a, b) return a[2] > b[2] end)
		local u = {}
		for _, x in ipairs(used) do u[#u + 1] = abilityName(x[1]) .. " " .. x[2] end
		if #u > 0 then lines[#lines + 1] = grey(table.concat(u, ", ")) end
		local o = {}
		for _, x in ipairs(info.others or {}) do
			if not x.prepull then o[#o + 1] = otherName(x) .. " " .. x.n end
		end
		if #o > 0 then lines[#lines + 1] = grey("Not in the trainer: " .. table.concat(o, ", ")) end
	elseif not Sim.message then
		lines[#lines + 1] = grey("Nothing imported yet.")
	end
	Sim.status:SetText(table.concat(lines, "\n"))

	local cmp = {}
	local last = ns.UI.lastRec
	if rec and last then
		cmp[#cmp + 1] = "|cffffd100Your last drill vs the sim|r"
		for i, l in ipairs(Sim.CompareLines(last)) do
			if i > 14 then break end
			cmp[#cmp + 1] = l
		end
	elseif rec then
		cmp[#cmp + 1] = grey("Finish a drill to compare it with the sim here.")
	end
	Sim.compare:SetText(table.concat(cmp, "\n"))

	local has = rec ~= nil
	if has then Sim.watchBtn:Enable(); Sim.ghostBtn:Enable(); Sim.clearBtn:Enable()
	else Sim.watchBtn:Disable(); Sim.ghostBtn:Disable(); Sim.clearBtn:Disable() end
	Sim.ghostBtn:SetText("Train against: " .. ((has and ns.db.simGhost) and "Sim" or "Bot"))
	Sim.hint:SetShown(Sim.PasteSize() == 0 and not Sim.box:HasFocus())
end
