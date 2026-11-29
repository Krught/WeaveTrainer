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
-- Replay: distance over time, with shots / swings / spells, and the
-- perfect ghost run on the same settings for comparison.

local Replay = {}
ns.Replay = Replay
local PAGE = 15       -- seconds per page
local CW, CH = 540, 150
local page, showGhost = 1, true

function Replay.Open()
	local UI = ns.UI
	if not UI.lastRec then ns.msg("finish a drill first.") return end
	page = 1
	Overlay.Open(Replay)
end

function Replay.Create()
	local UI = ns.UI
	local p = Overlay.New(Replay, "Replay")
	local prev = UI.button(p, "<", 26, function() page = max(1, page - 1); Replay.Refresh() end)
	prev:SetSize(26, 20); prev:SetPoint("LEFT", p.title, "RIGHT", 14, 0)
	Replay.pageText = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	Replay.pageText:SetPoint("LEFT", prev, "RIGHT", 6, 0)
	Replay.pageText:SetWidth(90)
	local nxt = UI.button(p, ">", 26, function() page = page + 1; Replay.Refresh() end)
	nxt:SetSize(26, 20); nxt:SetPoint("LEFT", Replay.pageText, "RIGHT", 6, 0)
	local ghost = UI.button(p, "", 100, function() showGhost = not showGhost; Replay.Refresh() end)
	ghost:SetSize(100, 20); ghost:SetPoint("LEFT", nxt, "RIGHT", 10, 0)
	Replay.ghostBtn = ghost

	local c = CreateFrame("Frame", nil, p)
	Replay.chart = c
	c:SetSize(CW, CH)
	c:SetPoint("TOPLEFT", 22, -40)
	local cbg = c:CreateTexture(nil, "BACKGROUND")
	cbg:SetColorTexture(1, 1, 1, 0.04)
	cbg:SetAllPoints()
	Replay.dead = c:CreateTexture(nil, "BORDER")
	Replay.dead:SetColorTexture(0.9, 0.15, 0.15, 0.18)
	Replay.melee = c:CreateTexture(nil, "BORDER")
	Replay.melee:SetColorTexture(0.2, 0.8, 0.2, 0.15)
	Replay.spot = c:CreateTexture(nil, "BORDER", nil, 1)
	Replay.spot:SetColorTexture(1, 0.8, 0.1, 0.6)
	Replay.spot:SetHeight(1)
	Replay.yLabels = {}
	for i = 1, 3 do
		local l = c:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
		Replay.yLabels[i] = l
	end
	Replay.lines, Replay.glines, Replay.marks, Replay.marksText = {}, {}, {}, {}
	Replay.text = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	Replay.text:SetPoint("TOPLEFT", c, "BOTTOMLEFT", 0, -6)
	Replay.text:SetWidth(CW)
	Replay.text:SetJustifyH("LEFT")
end

local function segment(pool, i, parent, r, g, b, a, thick)
	local l = pool[i]
	if not l then
		if parent.CreateLine then
			l = parent:CreateLine(nil, "ARTWORK")
		else
			l = parent:CreateTexture(nil, "ARTWORK")
		end
		pool[i] = l
	end
	if l.SetThickness then l:SetThickness(thick) end
	l:SetColorTexture(r, g, b, a)
	l:Show()
	return l
end

local function drawPath(pool, samples, t0, yOf, r, g, b, a, thick)
	local c, n = Replay.chart, 0
	local prevX, prevY
	for _, smp in ipairs(samples) do
		local t = smp[1]
		if t >= t0 - 0.1 and t <= t0 + PAGE + 0.1 then
			local x = (t - t0) / PAGE * CW
			local y = yOf(smp[2])
			if prevX then
				n = n + 1
				local l = segment(pool, n, c, r, g, b, a, thick)
				if l.SetStartPoint then
					l:SetStartPoint("BOTTOMLEFT", c, prevX, prevY)
					l:SetEndPoint("BOTTOMLEFT", c, x, y)
				else
					l:ClearAllPoints()
					l:SetSize(2, 2)
					l:SetPoint("CENTER", c, "BOTTOMLEFT", x, y)
				end
			end
			prevX, prevY = x, y
		end
	end
	for i = n + 1, #pool do pool[i]:Hide() end
end

local MARK_COLOR = {
	shot = { 0.35, 0.65, 1 }, swing = { 1, 0.55, 0.15 }, raptor = { 1, 0.85, 0.1 },
	spell = { 0.8, 0.5, 1 }, item = { 0.3, 1, 0.5 }, mech = { 1, 0.2, 0.2 },
}

function Replay.Refresh()
	local UI = ns.UI
	local rec, ghost = UI.lastRec, UI.lastGhost
	if not rec then return end
	local s = rec.settings
	local dur = rec.duration
	local pages = max(1, math.ceil(dur / PAGE))
	page = min(page, pages)
	local t0 = (page - 1) * PAGE
	Replay.pageText:SetText(("%d:%02d - %d:%02d"):format(floor(t0 / 60), t0 % 60, floor((t0 + PAGE) / 60), (t0 + PAGE) % 60))
	Replay.ghostBtn:SetText("Ghost: " .. (showGhost and "on" or "off"))

	local top = s.spot + 3
	local function yOf(d) return min(CH, max(0, d / top * CH)) end
	local c = Replay.chart
	Replay.melee:ClearAllPoints()
	Replay.melee:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", 0, 0)
	Replay.melee:SetPoint("TOPRIGHT", c, "BOTTOMRIGHT", 0, yOf(s.meleeRange))
	Replay.dead:ClearAllPoints()
	Replay.dead:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", 0, yOf(s.meleeRange))
	Replay.dead:SetPoint("TOPRIGHT", c, "BOTTOMRIGHT", 0, yOf(s.minRange))
	Replay.spot:ClearAllPoints()
	Replay.spot:SetPoint("LEFT", c, "BOTTOMLEFT", 0, yOf(s.spot))
	Replay.spot:SetPoint("RIGHT", c, "BOTTOMRIGHT", 0, yOf(s.spot))
	for i, v in ipairs({ s.meleeRange, s.minRange, s.spot }) do
		local l = Replay.yLabels[i]
		l:ClearAllPoints()
		l:SetPoint("RIGHT", c, "BOTTOMLEFT", -2, yOf(v))
		l:SetText(("%g"):format(floor(v * 10 + 0.5) / 10))
	end

	drawPath(Replay.glines, (showGhost and ghost) and ghost.samples or {}, t0, yOf, 0.7, 0.7, 0.7, 0.45, 3)
	drawPath(Replay.lines, rec.samples, t0, yOf, 1, 1, 1, 1, 2)

	-- Event markers along the top (you) and, faint, the bottom (ghost).
	local n = 0
	local function mark(ev, isGhost)
		local t = ev[1]
		if t < t0 or t > t0 + PAGE then return end
		n = n + 1
		local m = Replay.marks[n]
		if not m then m = c:CreateTexture(nil, "OVERLAY"); Replay.marks[n] = m end
		local col = MARK_COLOR[ev[2]] or MARK_COLOR.spell
		m:SetColorTexture(col[1], col[2], col[3], isGhost and 0.4 or 1)
		m:SetSize(2, isGhost and 6 or 10)
		m:ClearAllPoints()
		m:SetPoint(isGhost and "BOTTOM" or "TOP", c, isGhost and "BOTTOMLEFT" or "TOPLEFT", (t - t0) / PAGE * CW, 0)
		m:Show()
	end
	for _, ev in ipairs(rec.events) do mark(ev, false) end
	if showGhost and ghost then for _, ev in ipairs(ghost.events) do mark(ev, true) end end
	for i = n + 1, #Replay.marks do Replay.marks[i]:Hide() end

	local sm, gs = rec.summary, ghost and ghost.summary
	Replay.text:SetText(table.concat({
		"|cffffffffwhite|r = you   " .. (showGhost and "|cffaaaaaagrey|r = perfect ghost   " or "") ..
			"ticks: |cff5aa5ffAuto Shot|r |cffff8c26swing|r |cffffd100Raptor|r |cffcc80ffspell|r |cff40ff80item|r |cffff3333mechanic|r",
		("You: %d weaves, %.2fs wasted per weave, grade %s"):format(sm.weaves, sm.wastePerWeave, gradeText(sm.grade)) ..
			(gs and ("     Ghost: %d weaves, %.2fs per weave"):format(gs.weaves, gs.wastePerWeave) or ""),
	}, "\n"))
end
